begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='owner' limit 1),true);
do $$
declare rid uuid;rev bigint;k text;payload jsonb;lines jsonb;changes jsonb;tokens jsonb;n integer;before_moves bigint;dept uuid;outsider uuid;
begin
 select count(*) into n from public.kream_profiles p where kream_private.external_notifications_eligible(p.user_id);
 foreach k in array array['galleria-ktown','galleria-yorkmills','pat','bestco','eggs-morning','other'] loop
  rid=gen_random_uuid();select count(*) into before_moves from public.kream_finished_movements;
  payload=jsonb_build_object('recipient_key',k,'destination','Integration test: clinic','date',(now() at time zone 'America/Toronto')::date+1,'note','Factory integration rollback test','items','[{"product_id":"dubai-crack-chocolate","quantity":33},{"product_id":"canned-tea-assorted","quantity":12}]'::jsonb);
  perform public.kream_save_external_request(rid,payload,null);perform public.kream_save_external_request(rid,payload,null);
  if(select count(*) from public.kream_external_notifications where request_id=rid)<>n then raise exception 'Notification recipients incorrect';end if;
  if(select count(*) from public.kream_finished_movements)<>before_moves then raise exception 'Planning changed stock';end if;
  lines=public.kream_dispatch_preparation_snapshot('{}',array[rid]);
  if jsonb_array_length(lines)<>2 then raise exception 'External destination missing preparation';end if;
  select revision into rev from public.kream_external_dispatches where id=rid;
  payload=jsonb_set(payload,'{items,0,quantity}','34');perform public.kream_save_external_request(rid,payload,rev);
  if(select count(*) from public.kream_external_notifications where request_id=rid and read_at is null)<>n then raise exception 'Updated request notification duplication';end if;
  lines=public.kream_dispatch_preparation_snapshot('{}',array[rid]);
  select jsonb_agg(x||jsonb_build_object('quantity',(x->>'basis_quantity')::numeric,'checked',true)) into changes from jsonb_array_elements(lines)x;
  perform public.kream_save_dispatch_preparation(changes);
  begin perform public.kream_save_dispatch_preparation(changes);raise exception 'Stale check accepted';exception when serialization_failure then null;end;
  lines=public.kream_dispatch_preparation_snapshot('{}',array[rid]);
  select jsonb_agg(jsonb_build_object('product_id',x->>'product_id','revision',x->'revision','source_version',x->>'source_version')) into tokens from jsonb_array_elements(lines)x;
  perform public.kream_finalize_external_preparation(rid,payload->'items',tokens);perform public.kream_finalize_external_preparation(rid,payload->'items',tokens);
  if(select count(*) from public.kream_finished_movements where source_id=rid)<>2 then raise exception 'Duplicate stock deduction';end if;
  if exists(select 1 from public.kream_external_notifications where request_id=rid and read_at is null) then raise exception 'Finalized request retained unread alerts';end if;
 end loop;
 select p.user_id into dept from public.kream_profiles p where p.active and not p.access_blocked and p.role not in('owner','factory') and exists(select 1 from public.kream_memberships m where m.user_id=p.user_id and m.store_id in('galleria-ktown','galleria-yorkmills')) limit 1;
 if dept is not null then
  perform set_config('request.jwt.claim.sub',dept::text,true);
  if not kream_private.external_request_access('bestco') then raise exception 'Department cannot read its requests';end if;
  begin perform public.kream_save_external_request(gen_random_uuid(),payload,null);raise exception 'Department write escalation';exception when insufficient_privilege then null;end;
 end if;
 select p.user_id into outsider from public.kream_profiles p where p.active and not p.access_blocked and not kream_private.external_notifications_eligible(p.user_id) limit 1;
 if outsider is not null then
  perform set_config('request.jwt.claim.sub',outsider::text,true);
  begin perform public.kream_read_external_notifications('{}');raise exception 'Unrelated staff notification access';exception when insufficient_privilege then null;end;
 end if;
end $$;
rollback;
