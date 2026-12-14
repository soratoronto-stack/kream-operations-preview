-- YorkMills is an external Galleria destination; keep its regular-store active flag unchanged.
begin;
CREATE OR REPLACE FUNCTION kream_private.galleria_access(manage boolean DEFAULT false)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.kream_profiles p where p.user_id=auth.uid() and p.active and not p.access_blocked and (
 p.role='owner' or p.role='factory' and (not manage or p.factory_manager) or
 p.role='manager' and p.general_manager or
 (not manage or p.role='manager') and p.role in ('employee','manager') and exists(select 1 from public.kream_memberships m join public.kream_stores s on s.id=m.store_id and (s.active or s.id='galleria-yorkmills') where m.user_id=p.user_id and m.store_id in ('galleria-ktown','galleria-yorkmills'))));
$function$
;
create or replace function kream_private.galleria_store_access(target_store text,manage boolean default false) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(target_store in ('galleria-ktown','galleria-yorkmills') and exists(
 select 1 from public.kream_profiles p join public.kream_stores s on s.id=target_store and (s.active or s.id='galleria-yorkmills')
 where p.user_id=auth.uid() and p.active and not p.access_blocked and (
 p.role='owner' or p.role='factory' and (not manage or p.factory_manager) or p.role='manager' and p.general_manager or
 (not manage or p.role='manager') and p.role in ('employee','manager') and exists(select 1 from public.kream_memberships m where m.user_id=p.user_id and m.store_id=target_store))),false);
$$;
revoke all on function kream_private.galleria_store_access(text,boolean) from public,anon;
grant execute on function kream_private.galleria_store_access(text,boolean) to authenticated;
alter policy galleria_shipment_read on public.kream_galleria_shipments using(kream_private.galleria_store_access(store_id,false));
CREATE OR REPLACE FUNCTION kream_private.record_galleria_shipment(request_id uuid, payload jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor public.kream_profiles;prior public.kream_galleria_shipments;p public.kream_galleria_products;cat public.kream_catalog;i jsonb;q numeric;snap jsonb='[]';code text;seen text[]='{}';used text[]='{}';amt numeric;dt date;
begin
 if not kream_private.galleria_store_access(payload->>'store_id',false) then raise exception 'Not allowed' using errcode='42501';end if;
 if request_id is null or payload is null then raise exception 'Invalid request';end if;
 perform pg_advisory_xact_lock(hashtextextended('galleria-shipment:'||request_id::text,0));
 select * into prior from public.kream_galleria_shipments where id=request_id;
 if found then
 if prior.recorded_by<>auth.uid() or prior.request_payload<>payload then raise exception 'Request conflict';end if;return request_id;end if;
 if payload->>'store_id' not in ('galleria-ktown','galleria-yorkmills') or not exists(select 1 from public.kream_stores where id=payload->>'store_id' and (active or id='galleria-yorkmills')) then raise exception 'Inactive location';end if;
 dt=(payload->>'date')::date;
 if dt is null or dt>(now() at time zone 'America/Toronto')::date then raise exception 'Enter the actual dispatch date';end if;
 if length(coalesce(payload->>'note',''))>2000 or jsonb_typeof(payload->'items') is distinct from 'array' or jsonb_array_length(payload->'items') not between 1 and 200 then raise exception 'Invalid items';end if;
 select * into actor from public.kream_profiles where user_id=auth.uid();
 for i in select value from jsonb_array_elements(payload->'items') order by value->>'barcode' loop
 code=i->>'barcode';q=(i->>'quantity')::numeric;
 if q is null or q::text in ('NaN','Infinity','-Infinity') or q<=0 or q>100000 or trunc(q)<>q or code=any(seen) then raise exception 'Invalid quantity';end if;
 select * into p from public.kream_galleria_products where barcode=code and active for share;
 if not found then raise exception 'Unknown item';end if;
 seen=array_append(seen,code);
 snap=snap||jsonb_build_array(jsonb_build_object('barcode',code,'name_ko',p.name_ko,'name_en',p.name_en,'quantity',q,'price_cents',p.price_cents,'unit','EA','catalog_id',p.catalog_id,'stock_units_per_retail',p.stock_units_per_retail));
 if p.catalog_id is not null then
 if p.catalog_id=any(used) then raise exception 'Duplicate stock link';end if;used=array_append(used,p.catalog_id);
 select * into cat from public.kream_catalog where id=p.catalog_id and active and not archived for share;
 if not found then raise exception 'Linked stock item unavailable';end if;
 amt=q*p.stock_units_per_retail;
 insert into public.kream_finished_movements(product_id,order_unit,kind,source_id,delta,recorded_by) values(cat.id,cat.order_unit,'dispatch',request_id,-amt,auth.uid());
 insert into public.kream_finished_stock(product_id,order_unit,quantity) values(cat.id,cat.order_unit,-amt) on conflict(product_id,order_unit) do update set quantity=kream_finished_stock.quantity+excluded.quantity,revision=kream_finished_stock.revision+1,updated_at=now();
 end if;
 end loop;
 insert into public.kream_galleria_shipments(id,store_id,dispatch_date,note,items,request_payload,recorded_by,recorded_name) values(request_id,payload->>'store_id',dt,coalesce(payload->>'note',''),snap,payload,auth.uid(),actor.display_name);
 return request_id;
end;$function$
;
commit;

