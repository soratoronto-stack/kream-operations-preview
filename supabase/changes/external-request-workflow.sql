-- One source from request to production to actual dispatch. No stock moves on save.
alter table public.kream_external_dispatches add column if not exists recipient_key text;
alter table public.kream_external_dispatches add column if not exists revision bigint not null default 1;
alter table public.kream_external_dispatches add column if not exists updated_at timestamptz not null default now();
create or replace function kream_private.external_request_revision() returns trigger language plpgsql set search_path='' as $$begin new.revision=old.revision+1;new.updated_at=now();return new;end $$;
revoke all on function kream_private.external_request_revision() from public,anon,authenticated;
create trigger external_request_revision before update on public.kream_external_dispatches for each row execute function kream_private.external_request_revision();
create or replace function kream_private.external_recipient_key(dest text) returns text language sql immutable set search_path='' as $$
 select case regexp_replace(lower(dest),'[^a-z0-9]','','g') when 'ktowng' then 'galleria-ktown' when 'ktowngalleria' then 'galleria-ktown' when 'galleriaktown' then 'galleria-ktown' when 'ktown' then 'galleria-ktown' when 'yorkmillsg' then 'galleria-yorkmills' when 'yorkmillsgalleria' then 'galleria-yorkmills' when 'galleriayorkmills' then 'galleria-yorkmills' when 'yorkmills' then 'galleria-yorkmills' when 'patm' then 'pat' when 'pat' then 'pat' when 'bestco' then 'bestco' else 'other' end;
$$;
revoke all on function kream_private.external_recipient_key(text) from public,anon;
create or replace function kream_private.external_request_access(dest_key text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) or (dest_key in ('galleria-ktown','galleria-yorkmills') and kream_private.galleria_store_access(dest_key,false));
$$;
revoke all on function kream_private.external_request_access(text) from public,anon,authenticated;
create or replace function kream_private.external_request_list() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(e)-'request_payload'||jsonb_build_object('recipient_key',coalesce(e.recipient_key,kream_private.external_recipient_key(e.destination))) order by e.dispatch_date desc,e.created_at desc),'[]') from public.kream_external_dispatches e where kream_private.external_request_access(coalesce(e.recipient_key,kream_private.external_recipient_key(e.destination)));
$$;
revoke all on function kream_private.external_request_list() from public,anon,authenticated;
create or replace function public.kream_external_request_list() returns jsonb language sql security invoker set search_path='' as $$select kream_private.external_request_list();$$;
revoke all on function public.kream_external_request_list() from public,anon;
grant execute on function public.kream_external_request_list(),kream_private.external_request_list() to authenticated;

create or replace function kream_private.save_external_request(request_id uuid,payload jsonb,expected_revision bigint default null) returns uuid language plpgsql security definer set search_path='' as $$
declare actor public.kream_profiles;prior public.kream_external_dispatches;p public.kream_catalog;i jsonb;q numeric;canonical jsonb='[]';dest text;dest_key text;dt date;canonical_payload jsonb;
begin
 select * into actor from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory');if not found then raise insufficient_privilege;end if;
 if request_id is null or payload is null then raise exception 'INVALID_REQUEST';end if;
 perform pg_advisory_xact_lock(hashtextextended('external-dispatch:'||request_id::text,0));
 select * into prior from public.kream_external_dispatches where id=request_id for update;
 dest_key=payload->>'recipient_key';dest=case dest_key when 'galleria-ktown' then 'K-town(G)' when 'galleria-yorkmills' then 'York Mills Galleria' when 'pat' then 'PAT(M)' when 'bestco' then 'Bestco' when 'other' then btrim(payload->>'destination') end;
 dt=(payload->>'date')::date;
 if dest is null or length(dest) not between 1 and 160 or dt is null or length(coalesce(payload->>'note',''))>2000 or jsonb_typeof(payload->'items') is distinct from 'array' or jsonb_array_length(payload->'items') not between 1 and 200 then raise exception 'INVALID_REQUEST';end if;
 canonical_payload=jsonb_build_object('destination',dest,'purpose','trade','date',dt,'note',coalesce(payload->>'note',''),'items',payload->'items');
 -- A retry of the same create verifies its payload rather than creating another request.
 if prior.id is not null and expected_revision is null then
  if prior.recorded_by=auth.uid() and prior.request_payload=canonical_payload and prior.recipient_key=dest_key then return request_id;end if;raise exception 'REQUEST_CHANGED' using errcode='40001';
 end if;
 if prior.id is null then
  if expected_revision is not null then raise exception 'REQUEST_NOT_FOUND';end if;
  perform kream_private.external_dispatch('create',request_id,canonical_payload);
  update public.kream_external_dispatches set recipient_key=dest_key where id=request_id;return request_id;
 end if;
 if prior.status<>'ready' then raise exception 'ALREADY_FINALIZED';end if;
 if prior.revision<>expected_revision and prior.request_payload=canonical_payload and prior.recipient_key=dest_key then return request_id;end if;
 if prior.revision<>expected_revision then raise exception 'REQUEST_CHANGED' using errcode='40001';end if;
 for i in select value from jsonb_array_elements(payload->'items') order by value->>'product_id' loop
  select * into p from public.kream_catalog where id=i->>'product_id' and active and not archived and unit_confirmed and production_team is not null for share;
  if not found then raise exception 'INVALID_PRODUCT';end if;q=(i->>'quantity')::numeric;
  if q is null or q::text in ('NaN','Infinity','-Infinity') or q<=0 or q>100000 or trunc(q)<>q or exists(select 1 from jsonb_array_elements(canonical)x where x->>'product_id'=p.id) then raise exception 'INVALID_QUANTITY';end if;
  if exists(select 1 from jsonb_array_elements(prior.items)x where x->>'product_id'=p.id and x->>'order_unit'<>p.order_unit) then raise exception 'PRODUCT_UNIT_CHANGED';end if;
  canonical=canonical||jsonb_build_array(jsonb_build_object('product_id',p.id,'name_ko',p.name_ko,'name_en',p.name_en,'order_unit',p.order_unit,'quantity',q));
 end loop;
 update public.kream_external_dispatches set destination=dest,recipient_key=dest_key,dispatch_date=dt,items=canonical,note=coalesce(payload->>'note',''),request_payload=canonical_payload where id=request_id;
 -- Recompute price snapshots for an edited unshipped request only.
 update public.kream_external_price_snapshots set prices=(select coalesce(jsonb_agg(jsonb_build_object('product_id',x->>'product_id','price_cad',pr.price_cad,'quantity_factor',coalesce(pr.quantity_factor,1))),'[]') from jsonb_array_elements(canonical)x left join public.kream_external_prices pr on pr.destination=dest and pr.product_id=x->>'product_id'),created_at=now() where dispatch_id=request_id;
 return request_id;
end $$;
revoke all on function kream_private.save_external_request(uuid,jsonb,bigint) from public,anon,authenticated;
create or replace function public.kream_save_external_request(request_id uuid,payload jsonb,expected_revision bigint default null) returns uuid language sql security invoker set search_path='' as $$select kream_private.save_external_request(request_id,payload,expected_revision);$$;
revoke all on function public.kream_save_external_request(uuid,jsonb,bigint) from public,anon;
grant execute on function public.kream_save_external_request(uuid,jsonb,bigint),kream_private.save_external_request(uuid,jsonb,bigint) to authenticated;

create or replace function kream_private.finish_external_request(request_id uuid,expected_revision bigint,actual_items jsonb,cancel_request boolean default false) returns uuid language plpgsql security definer set search_path='' as $$
declare prior public.kream_external_dispatches;
begin
 if not exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) then raise insufficient_privilege;end if;
 perform pg_advisory_xact_lock(hashtextextended('external-dispatch:'||request_id::text,0));select * into prior from public.kream_external_dispatches where id=request_id for update;
 if prior.id is null then raise exception 'REQUEST_NOT_FOUND';end if;
 if prior.status='ready' and prior.revision is distinct from expected_revision then raise exception 'REQUEST_CHANGED' using errcode='40001';end if;
 if cancel_request then return kream_private.external_dispatch('cancel',request_id,'{}');end if;
 return kream_private.external_dispatch('finalize',request_id,jsonb_build_object('items',actual_items));
end $$;
revoke all on function kream_private.finish_external_request(uuid,bigint,jsonb,boolean) from public,anon,authenticated;
create or replace function public.kream_finish_external_request(request_id uuid,expected_revision bigint,actual_items jsonb,cancel_request boolean default false) returns uuid language sql security invoker set search_path='' as $$select kream_private.finish_external_request(request_id,expected_revision,actual_items,cancel_request);$$;
revoke all on function public.kream_finish_external_request(uuid,bigint,jsonb,boolean) from public,anon;
grant execute on function public.kream_finish_external_request(uuid,bigint,jsonb,boolean),kream_private.finish_external_request(uuid,bigint,jsonb,boolean) to authenticated;
