begin;
select set_config('request.jwt.claim.sub',(select user_id::text from kream_profiles where role='owner' and active and not access_blocked limit 1),true);
do $$
declare rid uuid=gen_random_uuid();rev bigint;payload jsonb;before_mov bigint;
begin
 select count(*) into before_mov from kream_finished_movements;
 payload=jsonb_build_object('recipient_key','bestco','date',(now() at time zone 'America/Toronto')::date+1,'note','Favorites rollback test','items','[{"product_id":"dubai-crack-chocolate","quantity":33},{"product_id":"canned-tea-assorted","quantity":12},{"product_id":"montblanc-sourdough-set","quantity":1}]'::jsonb);
 perform kream_save_external_request(rid,payload,null);perform kream_save_external_request(rid,payload,null);
 if not exists(select 1 from kream_external_dispatches d,jsonb_array_elements(d.items)i where d.id=rid and i->>'product_id'='dubai-crack-chocolate' and i->>'quantity'='33' and i->>'order_unit'='EA') then raise exception 'Canonical pieces incorrect';end if;
 if not exists(select 1 from kream_external_dispatches d,jsonb_array_elements(d.items)i where d.id=rid and i->>'product_id'='canned-tea-assorted' and i->>'quantity'='12' and i->>'name_ko'='티 캔 골고루 · 맛 무관') then raise exception 'Assorted tea incorrect';end if;
 if not exists(select 1 from kream_external_dispatches d,jsonb_array_elements(d.items)i where d.id=rid and i->>'product_id'='montblanc-sourdough-set' and i->>'order_unit'='Bag') then raise exception 'Montblanc unit incorrect';end if;
 if (select count(*) from kream_finished_movements)<>before_mov then raise exception 'Planning moved stock';end if;
 select revision into rev from kream_external_dispatches where id=rid;
 perform kream_finish_external_request(rid,rev,payload->'items',false);perform kream_finish_external_request(rid,rev,payload->'items',false);
 if(select count(*) from kream_finished_movements where source_id=rid and product_id='dubai-crack-chocolate')<>1 or(select sum(delta) from kream_finished_movements where source_id=rid and product_id='dubai-crack-chocolate')<>-33 then raise exception 'Wrong or duplicate deduction';end if;
end $$;
rollback;
