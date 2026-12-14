-- Factory stock is already deducted. This ledger acknowledges loading only.
create table if not exists public.kream_galleria_factory_confirmations (
 source_kind text not null check(source_kind in ('external','store')),
 source_id uuid not null,
 batch_id uuid not null,
 store_id text not null references public.kream_stores(id),
 dispatch_date date not null,
 items jsonb not null check(jsonb_typeof(items)='array'),
 note text not null default '',
 source_version text not null,
 recorded_by uuid not null references auth.users(id),
 recorded_name text not null,
 created_at timestamptz not null default now(),
 primary key(source_kind,source_id)
);
create index if not exists kream_galleria_factory_confirmations_history on public.kream_galleria_factory_confirmations(store_id,dispatch_date desc);
create index if not exists kream_galleria_factory_confirmations_batch on public.kream_galleria_factory_confirmations(batch_id);
alter table public.kream_galleria_factory_confirmations enable row level security;
revoke all on public.kream_galleria_factory_confirmations from anon,authenticated;
grant select on public.kream_galleria_factory_confirmations to authenticated;
create policy galleria_factory_history_read on public.kream_galleria_factory_confirmations for select to authenticated using(kream_private.galleria_store_access(store_id,false));

create or replace function kream_private.galleria_factory_sources(target_store text)
returns table(source_kind text,source_id uuid,store_id text,dispatch_date date,items jsonb,note text,source_version text,prepared_name text,prepared_at timestamptz)
language sql stable security definer set search_path='' as $$
 with raw as (
 select 'external'::text kind,e.id,target_store sid,e.dispatch_date as ship_day,
 coalesce((select jsonb_agg(jsonb_build_object('product_id',a->>'product_id','name_ko',p->>'name_ko','name_en',p->>'name_en','order_unit',coalesce(p->>'order_unit','EA'),'quantity',(a->>'quantity')::numeric) order by p->>'name_ko')
 from jsonb_array_elements(e.actual_items) a join jsonb_array_elements(e.items) p on p->>'product_id'=a->>'product_id' where (a->>'quantity')::numeric>0),'[]'::jsonb) its,
 coalesce(e.note,'') memo,e.finalized_name who,e.finalized_at moment
 from public.kream_external_dispatches e where e.status='dispatched' and
 case when regexp_replace(lower(e.destination),'[^a-z0-9]','','g') in ('yorkmillsgalleria','yorkmillsg','galleriayorkmills') then 'galleria-yorkmills'
 when regexp_replace(lower(e.destination),'[^a-z0-9]','','g') in ('ktowngalleria','galleriaktown','ktown') then 'galleria-ktown' end=target_store
 union all
 select 'store',d.id,d.store_id,o.delivery_date,
 coalesce((select jsonb_agg(jsonb_build_object('product_id',i.product_id,'name_ko',oi.name_ko,'name_en',oi.name_en,'order_unit',oi.order_unit,'quantity',i.quantity) order by oi.name_ko)
 from public.kream_dispatch_items i join public.kream_order_items oi on oi.order_id=d.order_id and oi.product_id=i.product_id where i.dispatch_id=d.id and i.quantity>0),'[]'::jsonb),
 coalesce(d.note,''),d.recorded_name,d.created_at from public.kream_dispatches d join public.kream_orders o on o.id=d.order_id where d.store_id=target_store
 ) select kind,id,sid,ship_day,its,memo,md5(jsonb_build_array(kind,id,sid,ship_day,its,memo,who,moment)::text),who,moment from raw;
$$;
revoke all on function kream_private.galleria_factory_sources(text) from public,anon,authenticated;

create or replace function kream_private.galleria_factory_queue(target_store text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not kream_private.galleria_store_access(target_store,false) then raise insufficient_privilege;end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.dispatch_date desc,s.prepared_at desc) from kream_private.galleria_factory_sources(target_store) s where jsonb_array_length(s.items)>0 and not exists(select 1 from public.kream_galleria_factory_confirmations c where c.source_kind=s.source_kind and c.source_id=s.source_id)),'[]'::jsonb);
end $$;
revoke all on function kream_private.galleria_factory_queue(text) from public,anon,authenticated;
create or replace function public.kream_galleria_factory_queue(target_store text) returns jsonb language sql security invoker set search_path='' as $$ select kream_private.galleria_factory_queue(target_store); $$;
revoke all on function public.kream_galleria_factory_queue(text) from public,anon;
grant execute on function public.kream_galleria_factory_queue(text),kream_private.galleria_factory_queue(text) to authenticated;

create or replace function kream_private.confirm_galleria_factory(request_id uuid,target_store text,source_tokens jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare s record; tok jsonb; who text; n integer;v_date date;expected integer;
begin
 if not kream_private.galleria_store_access(target_store,false) then raise insufficient_privilege;end if;
 if request_id is null or jsonb_typeof(source_tokens) is distinct from 'array' or jsonb_array_length(source_tokens)=0 or jsonb_array_length(source_tokens)>500 then raise exception 'INVALID_SOURCES';end if;
 expected=jsonb_array_length(source_tokens);
 if (select count(distinct (x->>'source_kind',x->>'source_id')) from jsonb_array_elements(source_tokens)x)<>expected then raise exception 'DUPLICATE_SOURCE';end if;
 perform pg_advisory_xact_lock(hashtextextended('galleria-batch:'||request_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended('galleria-store:'||target_store,0));
 select count(*) into n from public.kream_galleria_factory_confirmations where batch_id=request_id;
 if n>0 then
  if n<>expected or exists(select 1 from public.kream_galleria_factory_confirmations c where c.batch_id=request_id and (c.store_id<>target_store or c.recorded_by<>auth.uid() or not exists(select 1 from jsonb_array_elements(source_tokens)t where t->>'source_kind'=c.source_kind and t->>'source_id'=c.source_id::text and t->>'source_version'=c.source_version))) then raise exception 'RETRY_CHANGED';end if;
  return request_id;
 end if;
 select coalesce(nullif(display_name,''),'Staff') into who from public.kream_profiles where user_id=auth.uid();
 for tok in select value from jsonb_array_elements(source_tokens) order by value->>'source_kind',value->>'source_id' loop
  if tok->>'source_kind'='external' then perform 1 from public.kream_external_dispatches where id=(tok->>'source_id')::uuid for update;
  elsif tok->>'source_kind'='store' then perform 1 from public.kream_dispatches where id=(tok->>'source_id')::uuid for update;
  else raise exception 'INVALID_SOURCE';end if;
  select * into s from kream_private.galleria_factory_sources(target_store) x where x.source_kind=tok->>'source_kind' and x.source_id=(tok->>'source_id')::uuid;
  if not found or s.source_version is distinct from tok->>'source_version' or jsonb_array_length(s.items)=0 then raise exception 'SOURCE_CHANGED_RELOAD';end if;
  if v_date is not null and v_date<>s.dispatch_date then raise exception 'MIXED_DATES';end if;v_date=s.dispatch_date;
  insert into public.kream_galleria_factory_confirmations(source_kind,source_id,batch_id,store_id,dispatch_date,items,note,source_version,recorded_by,recorded_name)
  values(s.source_kind,s.source_id,request_id,target_store,s.dispatch_date,s.items,s.note,s.source_version,auth.uid(),who);
 end loop;
 return request_id;
end $$;
revoke all on function kream_private.confirm_galleria_factory(uuid,text,jsonb) from public,anon,authenticated;
create or replace function public.kream_confirm_galleria_factory(request_id uuid,target_store text,source_tokens jsonb) returns uuid language sql security invoker set search_path='' as $$select kream_private.confirm_galleria_factory(request_id,target_store,source_tokens);$$;
revoke all on function public.kream_confirm_galleria_factory(uuid,text,jsonb) from public,anon;
grant execute on function public.kream_confirm_galleria_factory(uuid,text,jsonb),kream_private.confirm_galleria_factory(uuid,text,jsonb) to authenticated;
