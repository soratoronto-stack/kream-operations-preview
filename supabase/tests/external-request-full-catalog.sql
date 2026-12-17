begin;
select set_config('request.jwt.claim.sub',(select user_id::text from kream_profiles where role='owner' and active and not access_blocked limit 1),true);
do $$
declare rid uuid=gen_random_uuid();pid text;before_n bigint;payload jsonb;rev bigint;
begin
 select id into pid from kream_catalog where active and not archived and unit_confirmed and production_team is null limit 1;
 if pid is null then raise exception 'Non-production fixture missing';end if;
 select count(*) into before_n from kream_finished_movements;
 payload=jsonb_build_object('recipient_key','bestco','date',(now() at time zone 'America/Toronto')::date+1,'note','Full catalog rollback test','items',jsonb_build_array(jsonb_build_object('product_id',pid,'quantity',2)));
 perform public.kream_save_external_request(rid,payload,null);perform public.kream_save_external_request(rid,payload,null);
 if not exists(select 1 from kream_external_dispatches where id=rid and items->0->>'product_id'=pid) then raise exception 'Non-production product missing';end if;
 select revision into rev from kream_external_dispatches where id=rid;payload=jsonb_set(payload,'{items,0,quantity}','4');perform public.kream_save_external_request(rid,payload,rev);
 if not exists(select 1 from kream_external_dispatches where id=rid and items->0->>'quantity'='4') then raise exception 'Non-production edit failed';end if;
 if(select count(*) from kream_finished_movements)<>before_n then raise exception 'Planning moved stock';end if;
end $$;
rollback;
