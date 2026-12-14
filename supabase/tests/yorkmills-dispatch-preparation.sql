-- Full round trip inside a rollback: no shipment or stock is changed by this test.
begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='owner' limit 1),true);
do $$
declare shipment uuid;lines jsonb;changes jsonb;tokens jsonb;actual jsonb;first_line jsonb;stale jsonb;n bigint;n2 bigint;
begin
 select id into shipment from public.kream_external_dispatches where destination='York Mills Galleria' and status='ready' order by created_at desc limit 1;
 if shipment is null then raise exception 'Need a ready York Mills fixture';end if;
 lines=public.kream_dispatch_preparation_snapshot('{}',array[shipment]);
 if jsonb_array_length(lines)<>(select jsonb_array_length(items) from public.kream_external_dispatches where id=shipment) then raise exception 'Missing source lines';end if;
 first_line=lines->0;stale=jsonb_build_array(first_line||jsonb_build_object('quantity',0,'checked',true));
 perform public.kream_save_dispatch_preparation(stale);
 begin perform public.kream_save_dispatch_preparation(stale);raise exception 'Stale write accepted';exception when serialization_failure then null;end;
 lines=public.kream_dispatch_preparation_snapshot('{}',array[shipment]);
 if not(lines->0->>'checked')::boolean or (lines->0->>'quantity')::numeric<>0 then raise exception 'Zero not preserved';end if;
 select jsonb_agg(value||jsonb_build_object('quantity',(value->>'basis_quantity')::numeric,'checked',true)) into changes from jsonb_array_elements(lines);
 perform public.kream_save_dispatch_preparation(changes);
 lines=public.kream_dispatch_preparation_snapshot('{}',array[shipment]);
 select jsonb_agg(jsonb_build_object('product_id',value->>'product_id','quantity',(value->>'quantity')::numeric)),jsonb_agg(jsonb_build_object('product_id',value->>'product_id','revision',(value->>'revision')::bigint,'source_version',value->>'source_version')) into actual,tokens from jsonb_array_elements(lines);
 begin perform public.kream_finalize_external_preparation(shipment,actual,'[]');raise exception 'Unchecked finalize accepted';exception when invalid_parameter_value then null;end;
 n=(select count(*) from public.kream_finished_movements where source_id=shipment);
 perform public.kream_finalize_external_preparation(shipment,actual,tokens);
 n2=(select count(*) from public.kream_finished_movements where source_id=shipment);
 if n2-n<>jsonb_array_length(actual) then raise exception 'Stock movements mismatch';end if;
 perform public.kream_finalize_external_preparation(shipment,actual,tokens);
 if n2<>(select count(*) from public.kream_finished_movements where source_id=shipment) then raise exception 'Duplicate stock movement';end if;
 if jsonb_array_length(public.kream_dispatch_preparation_snapshot('{}',array[shipment]))<>0 then raise exception 'Finalized shipment remains pending';end if;
 if exists(select 1 from public.kream_orders where id=shipment) then raise exception 'Duplicate store order';end if;
 if has_function_privilege('anon','public.kream_save_dispatch_preparation(jsonb)','execute') or has_table_privilege('authenticated','public.kream_external_dispatch_checks','update') then raise exception 'Unexpected client write privilege';end if;
end $$;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='employee' limit 1),true);
do $$begin
 begin perform public.kream_dispatch_preparation_snapshot('{}','{}');raise exception 'Employee read accepted';exception when insufficient_privilege then null;end;
 begin perform public.kream_save_dispatch_preparation('[]');raise exception 'Employee write accepted';exception when insufficient_privilege then null;end;
end $$;
rollback;
