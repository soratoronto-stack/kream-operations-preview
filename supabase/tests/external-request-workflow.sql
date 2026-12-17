begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='owner' limit 1),true);
do $$
declare k text;rid uuid;rev bigint;pid text;payload jsonb;before_qty jsonb;before_mov bigint;emp uuid;
begin
 select id into pid from public.kream_catalog where active and not archived and unit_confirmed and production_team is not null limit 1;
 select jsonb_agg(to_jsonb(s) order by product_id,order_unit) into before_qty from public.kream_finished_stock s;select count(*) into before_mov from public.kream_finished_movements;
 foreach k in array array['galleria-ktown','galleria-yorkmills','pat','bestco','eggs-morning','other'] loop
  rid=gen_random_uuid();payload=jsonb_build_object('recipient_key',k,'destination','External test clinic','date',(now() at time zone 'America/Toronto')::date+1,'note','Rollback external request test','items',jsonb_build_array(jsonb_build_object('product_id',pid,'quantity',3)));
  perform public.kream_save_external_request(rid,payload,null);perform public.kream_save_external_request(rid,payload,null);
  select revision into rev from public.kream_external_dispatches where id=rid;
  if not exists(select 1 from jsonb_array_elements(public.kream_external_request_list())x where x->>'id'=rid::text and x->>'status'='ready') then raise exception 'Request missing';end if;
  payload=jsonb_set(payload,'{items,0,quantity}','5');perform public.kream_save_external_request(rid,payload,rev);perform public.kream_save_external_request(rid,payload,rev);
  begin perform public.kream_save_external_request(rid,jsonb_set(payload,'{items,0,quantity}','9'),rev);raise exception 'Stale overwrite allowed';exception when serialization_failure then null;end;
  if (select count(*) from public.kream_finished_movements)<>before_mov or before_qty is distinct from(select jsonb_agg(to_jsonb(s) order by product_id,order_unit) from public.kream_finished_stock s) then raise exception 'Planning changed stock';end if;
  select revision into rev from public.kream_external_dispatches where id=rid;
  if k='bestco' then
   perform public.kream_finish_external_request(rid,rev,'[]',true);
   if (select status from public.kream_external_dispatches where id=rid)<>'cancelled' then raise exception 'Cancel failed';end if;
  else
   perform public.kream_finish_external_request(rid,rev,jsonb_build_array(jsonb_build_object('product_id',pid,'quantity',2)),false);
   perform public.kream_finish_external_request(rid,rev,jsonb_build_array(jsonb_build_object('product_id',pid,'quantity',2)),false);
   if (select count(*) from public.kream_finished_movements where source_id=rid)<>1 or (select sum(delta) from public.kream_finished_movements where source_id=rid)<>-2 then raise exception 'Duplicate or incorrect stock deduction';end if;
  end if;
  -- Start baseline for next independent fixture.
  select jsonb_agg(to_jsonb(s) order by product_id,order_unit) into before_qty from public.kream_finished_stock s;select count(*) into before_mov from public.kream_finished_movements;
 end loop;
 begin perform public.kream_save_external_request(gen_random_uuid(),jsonb_set(payload,'{destination}','"  "'),null);raise exception 'Blank custom allowed';exception when raise_exception then if sqlerrm='Blank custom allowed' then raise;end if;end;
 select user_id into emp from public.kream_profiles where active and not access_blocked and role='employee' limit 1;perform set_config('request.jwt.claim.sub',emp::text,true);
 if exists(select 1 from jsonb_array_elements(public.kream_external_request_list())x where x->>'recipient_key' not in ('galleria-ktown','galleria-yorkmills') or not kream_private.galleria_store_access(x->>'recipient_key',false)) then raise exception 'Recipient scope leaked';end if;
 begin perform public.kream_save_external_request(gen_random_uuid(),payload,null);raise exception 'Employee write allowed';exception when insufficient_privilege then null;end;
end $$;
rollback;
