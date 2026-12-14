begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='owner' limit 1),true);
do $$
declare target text;rid uuid;payload jsonb;code text;linked text;stock_before numeric;stock_after numeric;emp uuid;
begin
 select barcode,catalog_id into code,linked from public.kream_galleria_products where active and catalog_id is not null and exists(select 1 from public.kream_catalog c where c.id=catalog_id and c.active and not c.archived) limit 1;
 if code is null then raise exception 'Need linked product fixture';end if;
 foreach target in array array['galleria-ktown','galleria-yorkmills'] loop
  rid=gen_random_uuid();payload=jsonb_build_object('store_id',target,'date',(now() at time zone 'America/Toronto')::date,'note','Location-isolation rollback test','items',jsonb_build_array(jsonb_build_object('barcode',code,'quantity',1)));
  perform public.kream_record_galleria_shipment(rid,payload);
  if not exists(select 1 from public.kream_galleria_shipments where id=rid and store_id=target and request_payload=payload) then raise exception 'Wrong destination saved';end if;
  stock_before=(select sum(delta) from public.kream_finished_movements where source_id=rid);
  perform public.kream_record_galleria_shipment(rid,payload);
  stock_after=(select sum(delta) from public.kream_finished_movements where source_id=rid);
  if stock_before is distinct from stock_after then raise exception 'Duplicate stock deduction';end if;
  begin perform public.kream_record_galleria_shipment(rid,jsonb_set(payload,'{store_id}',to_jsonb(case when target='galleria-ktown' then 'galleria-yorkmills' else 'galleria-ktown' end)));raise exception 'Changed retry accepted';exception when raise_exception then if sqlerrm='Changed retry accepted' then raise;end if;end;
 end loop;
 select user_id into emp from public.kream_profiles where active and not access_blocked and role='employee' and not general_manager limit 1;
 if emp is null then raise exception 'Need employee fixture';end if;
 delete from public.kream_memberships where user_id=emp;
 insert into public.kream_memberships(user_id,store_id) values(emp,'galleria-yorkmills');
 perform set_config('request.jwt.claim.sub',emp::text,true);
 if not kream_private.galleria_store_access('galleria-yorkmills',false) or kream_private.galleria_store_access('galleria-ktown',false) or kream_private.galleria_store_access(null,false) then raise exception 'Cross-location access';end if;
 begin perform public.kream_record_galleria_shipment(gen_random_uuid(),jsonb_build_object('store_id','galleria-ktown'));raise exception 'Unauthorized destination accepted';exception when insufficient_privilege then null;end;
end $$;
set local role authenticated;
do $$begin
 if exists(select 1 from public.kream_galleria_shipments where store_id='galleria-ktown') then raise exception 'Cross-location RLS read';end if;
end $$;
reset role;
rollback;
