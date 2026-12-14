-- Preparation checks reference external shipments, never duplicate store orders or stock movements.
begin;
create table public.kream_external_dispatch_checks (
 order_id uuid not null references public.kream_external_dispatches(id),
 product_id text not null,
 basis_quantity numeric not null check(basis_quantity>0),
 source_version text not null,
 quantity numeric not null check(quantity>=0 and quantity<=basis_quantity and quantity=trunc(quantity)),
 checked boolean not null default false,
 revision bigint not null default 1,
 updated_by uuid not null references public.kream_profiles(user_id),
 updated_at timestamptz not null default now(),
 primary key(order_id,product_id)
);
alter table public.kream_external_dispatch_checks enable row level security;
revoke all on public.kream_external_dispatch_checks from public,anon,authenticated;
grant select on public.kream_external_dispatch_checks to authenticated;
create policy external_check_factory_read on public.kream_external_dispatch_checks for select to authenticated
 using(exists(select 1 from public.kream_profiles p where p.user_id=(select auth.uid()) and p.active and not p.access_blocked and p.role in ('owner','factory')));

create function kream_private.external_preparation_lines(ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) then raise exception 'Factory access required' using errcode='42501';end if;
 if coalesce(cardinality(ids),0)>500 then raise exception 'Too many shipments' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('order_id',e.id,'product_id',i->>'product_id','basis_quantity',(i->>'quantity')::numeric,
  'source_kind','external','source_version',md5(e.items::text||e.dispatch_date::text||e.status),
  'quantity',c.quantity,'revision',coalesce(c.revision,0),'checked',coalesce(c.checked and c.basis_quantity=(i->>'quantity')::numeric and c.source_version=md5(e.items::text||e.dispatch_date::text||e.status),false)) order by e.id,i->>'product_id'),'[]'::jsonb)
 from public.kream_external_dispatches e cross join lateral jsonb_array_elements(e.items) i
 left join public.kream_external_dispatch_checks c on c.order_id=e.id and c.product_id=i->>'product_id'
 where e.id=any(ids) and e.status='ready' and (i->>'quantity')::numeric>0
 and e.destination~*'^(York\s*Mills\s*(Galleria|\(G\))?|Galleria\s*[·-]?\s*York\s*Mills|욕밀스?\s*갤러리아)$');
end $$;
revoke all on function kream_private.external_preparation_lines(uuid[]) from public,anon;
grant execute on function kream_private.external_preparation_lines(uuid[]) to authenticated;

create function public.kream_dispatch_preparation_snapshot(ids uuid[],external_ids uuid[]) returns jsonb
language sql stable security invoker set search_path='' as $$
 select public.kream_workflow_snapshot('dispatch',ids)||kream_private.external_preparation_lines(external_ids);
$$;
revoke all on function public.kream_dispatch_preparation_snapshot(uuid[],uuid[]) from public,anon;
grant execute on function public.kream_dispatch_preparation_snapshot(uuid[],uuid[]) to authenticated;

create function kream_private.save_dispatch_preparation(changes jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare x jsonb;l jsonb;old public.kream_external_dispatch_checks;regular jsonb;external_ids uuid[];regular_ids uuid[];q numeric;
begin
 if auth.uid() is null or not exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) then raise exception 'Factory access required' using errcode='42501';end if;
 if jsonb_typeof(changes) is distinct from 'array' or jsonb_array_length(changes) not between 1 and 1000 then raise exception 'Invalid checks' using errcode='22023';end if;
 if (select count(distinct(v->>'order_id',v->>'product_id')) from jsonb_array_elements(changes)v)<>jsonb_array_length(changes) then raise exception 'Duplicate check' using errcode='22023';end if;
 select coalesce(jsonb_agg(v) filter(where coalesce(v->>'source_kind','')<>'external'),'[]'),array_agg(distinct(v->>'order_id')::uuid) filter(where v->>'source_kind'='external'),array_agg(distinct(v->>'order_id')::uuid) filter(where coalesce(v->>'source_kind','')<>'external')
 into regular,external_ids,regular_ids from jsonb_array_elements(changes)v;
 -- Consistent lock order; the entire mixed-store row is atomic on a stale check.
 perform 1 from public.kream_orders where id=any(regular_ids) order by id for update;
 perform 1 from public.kream_external_dispatches where id=any(external_ids) order by id for update;
 if jsonb_array_length(regular)>0 then perform public.kream_save_workflow_checks('dispatch',regular);end if;
 for x in select value from jsonb_array_elements(changes) where value->>'source_kind'='external' order by value->>'order_id',value->>'product_id' loop
  select value into l from jsonb_array_elements(kream_private.external_preparation_lines(external_ids)) where value->>'order_id'=x->>'order_id' and value->>'product_id'=x->>'product_id';
  if l is null then raise exception 'Shipment source changed' using errcode='40001';end if;
  select * into old from public.kream_external_dispatch_checks where order_id=(x->>'order_id')::uuid and product_id=x->>'product_id';
  if coalesce(old.revision,0) is distinct from (x->>'revision')::bigint or l->>'source_version' is distinct from x->>'source_version' or (l->>'basis_quantity')::numeric is distinct from (x->>'basis_quantity')::numeric then raise exception 'A coworker changed this item' using errcode='40001';end if;
  q=(x->>'quantity')::numeric;
  if jsonb_typeof(x->'quantity') is distinct from 'number' or jsonb_typeof(x->'checked') is distinct from 'boolean' or q is null or q::text in ('NaN','Infinity','-Infinity') or q<0 or q>(l->>'basis_quantity')::numeric or q<>trunc(q) then raise exception 'Invalid quantity' using errcode='22023';end if;
  insert into public.kream_external_dispatch_checks(order_id,product_id,basis_quantity,source_version,quantity,checked,updated_by)
   values((x->>'order_id')::uuid,x->>'product_id',(l->>'basis_quantity')::numeric,l->>'source_version',q,(x->>'checked')::boolean,auth.uid())
   on conflict(order_id,product_id) do update set basis_quantity=excluded.basis_quantity,source_version=excluded.source_version,quantity=excluded.quantity,checked=excluded.checked,revision=public.kream_external_dispatch_checks.revision+1,updated_by=auth.uid(),updated_at=now();
 end loop;
 return public.kream_dispatch_preparation_snapshot(coalesce(regular_ids,'{}'),coalesce(external_ids,'{}'));
end $$;
revoke all on function kream_private.save_dispatch_preparation(jsonb) from public,anon;
grant execute on function kream_private.save_dispatch_preparation(jsonb) to authenticated;
create function public.kream_save_dispatch_preparation(changes jsonb) returns jsonb
language sql security invoker set search_path='' as $$select kream_private.save_dispatch_preparation(changes);$$;
revoke all on function public.kream_save_dispatch_preparation(jsonb) from public,anon;
grant execute on function public.kream_save_dispatch_preparation(jsonb) to authenticated;

create function kream_private.finalize_external_preparation(request_id uuid,actual_items jsonb,check_tokens jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare e public.kream_external_dispatches;l jsonb;x jsonb;tok jsonb;lines jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) then raise exception 'Factory access required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('external-dispatch:'||request_id::text,0));
 select * into e from public.kream_external_dispatches where id=request_id for update;
 if e.id is null then raise exception 'Shipment not found' using errcode='22023';end if;
 if e.status='dispatched' then return kream_private.external_dispatch('finalize',request_id,jsonb_build_object('items',actual_items));end if;
 lines=kream_private.external_preparation_lines(array[request_id]);
 if jsonb_array_length(lines)=0 or jsonb_typeof(actual_items) is distinct from 'array' or jsonb_typeof(check_tokens) is distinct from 'array' or jsonb_array_length(actual_items)<>jsonb_array_length(lines) or jsonb_array_length(check_tokens)<>jsonb_array_length(lines) then raise exception 'Check every item' using errcode='22023';end if;
 for l in select value from jsonb_array_elements(lines) loop
  if (select count(*) from jsonb_array_elements(actual_items) a where a->>'product_id'=l->>'product_id')<>1 or (select count(*) from jsonb_array_elements(check_tokens) a where a->>'product_id'=l->>'product_id')<>1 then raise exception 'Check every item' using errcode='22023';end if;
  select value into x from jsonb_array_elements(actual_items) where value->>'product_id'=l->>'product_id';
  select value into tok from jsonb_array_elements(check_tokens) where value->>'product_id'=l->>'product_id';
  if not(l->>'checked')::boolean or (l->>'revision')::bigint is distinct from (tok->>'revision')::bigint or l->>'source_version' is distinct from tok->>'source_version' or (l->>'quantity')::numeric is distinct from (x->>'quantity')::numeric then raise exception 'Dispatch checks changed' using errcode='40001';end if;
 end loop;
 return kream_private.external_dispatch('finalize',request_id,jsonb_build_object('items',actual_items));
end $$;
revoke all on function kream_private.finalize_external_preparation(uuid,jsonb,jsonb) from public,anon;
grant execute on function kream_private.finalize_external_preparation(uuid,jsonb,jsonb) to authenticated;
create function public.kream_finalize_external_preparation(request_id uuid,actual_items jsonb,check_tokens jsonb) returns uuid
language sql security invoker set search_path='' as $$select kream_private.finalize_external_preparation(request_id,actual_items,check_tokens);$$;
revoke all on function public.kream_finalize_external_preparation(uuid,jsonb,jsonb) from public,anon;
grant execute on function public.kream_finalize_external_preparation(uuid,jsonb,jsonb) to authenticated;
do $$begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_external_dispatch_checks') then alter publication supabase_realtime add table public.kream_external_dispatch_checks;end if;
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_external_dispatches') then alter publication supabase_realtime add table public.kream_external_dispatches;end if;
end $$;
commit;
