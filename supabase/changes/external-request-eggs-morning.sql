create or replace function kream_private.external_recipient_key(dest text) returns text language sql immutable set search_path='' as $$
 select case regexp_replace(lower(dest),'[^a-z0-9]','','g') when 'ktowng' then 'galleria-ktown' when 'ktowngalleria' then 'galleria-ktown' when 'galleriaktown' then 'galleria-ktown' when 'ktown' then 'galleria-ktown' when 'yorkmillsg' then 'galleria-yorkmills' when 'yorkmillsgalleria' then 'galleria-yorkmills' when 'galleriayorkmills' then 'galleria-yorkmills' when 'yorkmills' then 'galleria-yorkmills' when 'patm' then 'pat' when 'pat' then 'pat' when 'bestco' then 'bestco' when 'eggsmorning' then 'eggs-morning' when 'eggmorning' then 'eggs-morning' else 'other' end;
$$;
-- Use the same active confirmed catalog as store ordering, including supplies. Planning never deducts stock.
create or replace function kream_private.save_external_request(request_id uuid,payload jsonb,expected_revision bigint default null) returns uuid language plpgsql security definer set search_path='' as $$
declare actor public.kream_profiles;prior public.kream_external_dispatches;p public.kream_catalog;i jsonb;q numeric;canonical jsonb='[]';dest text;dest_key text;dt date;canonical_payload jsonb;
begin
 select * into actor from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory');if not found then raise insufficient_privilege;end if;
 if request_id is null or payload is null then raise exception 'INVALID_REQUEST';end if;
 perform pg_advisory_xact_lock(hashtextextended('external-dispatch:'||request_id::text,0));
 select * into prior from public.kream_external_dispatches where id=request_id for update;
 dest_key=payload->>'recipient_key';dest=case dest_key when 'galleria-ktown' then 'K-town(G)' when 'galleria-yorkmills' then 'York Mills Galleria' when 'pat' then 'PAT(M)' when 'bestco' then 'Bestco' when 'eggs-morning' then 'Egg''s morning' when 'other' then btrim(payload->>'destination') end;
 dt=(payload->>'date')::date;
 if dest is null or length(dest) not between 1 and 160 or dt is null or length(coalesce(payload->>'note',''))>2000 or jsonb_typeof(payload->'items') is distinct from 'array' or jsonb_array_length(payload->'items') not between 1 and 200 then raise exception 'INVALID_REQUEST';end if;
 canonical_payload=jsonb_build_object('destination',dest,'purpose','trade','date',dt,'note',coalesce(payload->>'note',''),'items',payload->'items');
 -- A retry of the same create verifies its payload rather than creating another request.
 if prior.id is not null and expected_revision is null then
  if prior.recorded_by=auth.uid() and prior.request_payload=canonical_payload and prior.recipient_key=dest_key then return request_id;end if;raise exception 'REQUEST_CHANGED' using errcode='40001';
 end if;
 if prior.id is null then
  if expected_revision is not null then raise exception 'REQUEST_NOT_FOUND';end if;

 end if;
 if prior.id is not null and prior.status<>'ready' then raise exception 'ALREADY_FINALIZED';end if;
 if prior.revision<>expected_revision and prior.request_payload=canonical_payload and prior.recipient_key=dest_key then return request_id;end if;
 if prior.revision<>expected_revision then raise exception 'REQUEST_CHANGED' using errcode='40001';end if;
 for i in select value from jsonb_array_elements(payload->'items') order by value->>'product_id' loop
  select * into p from public.kream_catalog where id=i->>'product_id' and active and not archived and unit_confirmed for share;
  if not found then raise exception 'INVALID_PRODUCT';end if;q=(i->>'quantity')::numeric;
  if q is null or q::text in ('NaN','Infinity','-Infinity') or q<=0 or q>100000 or trunc(q)<>q or exists(select 1 from jsonb_array_elements(canonical)x where x->>'product_id'=p.id) then raise exception 'INVALID_QUANTITY';end if;
  if exists(select 1 from jsonb_array_elements(prior.items)x where x->>'product_id'=p.id and x->>'order_unit'<>p.order_unit) then raise exception 'PRODUCT_UNIT_CHANGED';end if;
  canonical=canonical||jsonb_build_array(jsonb_build_object('product_id',p.id,'name_ko',p.name_ko,'name_en',p.name_en,'order_unit',p.order_unit,'quantity',q));
 end loop;
 if prior.id is null then
  insert into public.kream_external_dispatches(id,destination,recipient_key,purpose,dispatch_date,note,items,request_payload,recorded_by,recorded_name) values(request_id,dest,dest_key,'trade',dt,coalesce(payload->>'note',''),canonical,canonical_payload,actor.user_id,actor.display_name);return request_id;
 end if;
 update public.kream_external_dispatches set destination=dest,recipient_key=dest_key,dispatch_date=dt,items=canonical,note=coalesce(payload->>'note',''),request_payload=canonical_payload where id=request_id;
 -- Recompute price snapshots for an edited unshipped request only.
 update public.kream_external_price_snapshots set prices=(select coalesce(jsonb_agg(jsonb_build_object('product_id',x->>'product_id','price_cad',pr.price_cad,'quantity_factor',coalesce(pr.quantity_factor,1))),'[]') from jsonb_array_elements(canonical)x left join public.kream_external_prices pr on pr.destination=dest and pr.product_id=x->>'product_id'),created_at=now() where dispatch_id=request_id;
 return request_id;
end $$;
