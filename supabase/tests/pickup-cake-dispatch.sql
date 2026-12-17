begin;
do $test$
declare u uuid; f uuid; refs jsonb; changes jsonb; rev bigint; qty integer; denied boolean;
begin
 select user_id into u from public.kream_profiles where role='owner' and active and not access_blocked limit 1;
 select user_id into f from public.kream_profiles where role='factory' and active and not access_blocked limit 1;
 if u is null or f is null then raise exception 'Test profiles unavailable';end if;
 insert into public.kream_cake_reservations(source_order_id,order_number,status,store_id,pickup_date,items,source_modified_at,source_exported_at,content_hash)
 values(900000000001,'CAKE-ROLLBACK-TEST','processing','finch','2100-01-01','[{"name":"Fixture Cake - 4-in","quantity":2,"options":[{"label":"Size","value":"4-in"}]},{"name":"Cookie gift set","quantity":1}]',now(),now(),'fixture-v1');
 perform set_config('request.jwt.claim.sub',u::text,true);
 changes='[{"source_order_id":900000000001,"source_hash":"fixture-v1","revision":0,"item_index":0,"quantity":1,"checked":true}]';
 perform public.kream_check_pickup_cakes(changes);
 select revision into rev from public.kream_cake_shipments where source_order_id=900000000001;
 if rev<>1 then raise exception 'First revision mismatch';end if;
 denied=false;begin perform public.kream_check_pickup_cakes(changes);exception when serialization_failure then denied=true;end;
 if not denied then raise exception 'Stale revision accepted';end if;
 denied=false;begin perform public.kream_check_pickup_cakes(jsonb_set(jsonb_set(changes,'{0,revision}','1'),'{0,quantity}','3'));exception when invalid_parameter_value then denied=true;end;
 if not denied then raise exception 'Excess quantity accepted';end if;
 refs='[{"source_order_id":900000000001,"source_hash":"fixture-v1","revision":1}]';
 denied=false;begin perform public.kream_load_pickup_cakes('finch','2099-12-31',refs);exception when serialization_failure then denied=true;end;
 if not denied then raise exception 'Wrong pickup date accepted';end if;
 perform public.kream_load_pickup_cakes('finch','2100-01-01',refs);
 perform public.kream_load_pickup_cakes('finch','2100-01-01',refs);
 select revision,(finalized_items->0->>'quantity')::integer into rev,qty from public.kream_cake_shipments where source_order_id=900000000001;
 if qty<>1 or rev<>2 then raise exception 'Finalize snapshot/retry failed';end if;
 perform public.kream_receive_pickup_cakes(900000000001,rev,'{"0":0}','',false);
 perform public.kream_receive_pickup_cakes(900000000001,rev+1,'{}','',true);
 perform public.kream_receive_pickup_cakes(900000000001,rev+1,'{}','',true);
 if not exists(select 1 from public.kream_cake_shipments where source_order_id=900000000001 and received_at is not null and receipt_checks->'0'->>'quantity'='0') then raise exception 'Zero receipt did not close';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000000',true);
 denied=false;begin perform public.kream_check_pickup_cakes(changes);exception when insufficient_privilege then denied=true;end;
 if not denied then raise exception 'Unapproved actor accepted';end if;
 if kream_private.is_pickup_cake('{"name":"Cookie Gift Set","options":[{"label":"Message","value":"6 inch cake please"}]}') then raise exception 'Message incorrectly classified as cake';end if;
end $test$;
select 'PASS: exact pickup date, source revisions, over-quantity rejection, immutable snapshots, retry, zero receipt closure, denied actor, gift classification' verification;
rollback;
