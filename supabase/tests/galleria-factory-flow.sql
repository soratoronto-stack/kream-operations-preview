begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where active and not access_blocked and role='owner' limit 1),true);
do $$
declare src uuid;batch uuid=gen_random_uuid();tokens jsonb;before_count bigint;emp uuid;v text;
begin
 select id into src from public.kream_external_dispatches where status='ready' and destination='York Mills Galleria' limit 1;
 if src is null then raise exception 'Need source fixture';end if;
 -- Simulate a previously finalized factory source, inside rollback only.
 update public.kream_external_dispatches set status='dispatched',actual_items=(select jsonb_agg(jsonb_build_object('product_id',i->>'product_id','quantity',case when n=1 then 0 else (i->>'quantity')::numeric end)) from jsonb_array_elements(items) with ordinality a(i,n)),finalized_name='Rollback factory',finalized_at=now() where id=src;
 if jsonb_array_length(public.kream_galleria_factory_queue('galleria-yorkmills'))<>1 then raise exception 'Missing queue source';end if;
 select jsonb_build_array(jsonb_build_object('source_kind',s.source_kind,'source_id',s.source_id,'source_version',s.source_version)) into tokens from kream_private.galleria_factory_sources('galleria-yorkmills') s where source_id=src;
 select count(*) into before_count from public.kream_finished_movements;
 begin perform public.kream_confirm_galleria_factory(gen_random_uuid(),'galleria-ktown',tokens);raise exception 'Wrong store accepted';exception when raise_exception then if sqlerrm='Wrong store accepted' then raise;end if;end;
 begin perform public.kream_confirm_galleria_factory(gen_random_uuid(),'galleria-yorkmills',jsonb_set(tokens,'{0,source_version}','"stale"'));raise exception 'Stale source accepted';exception when raise_exception then if sqlerrm='Stale source accepted' then raise;end if;end;
 perform public.kream_confirm_galleria_factory(batch,'galleria-yorkmills',tokens);
 if not exists(select 1 from public.kream_galleria_factory_confirmations where batch_id=batch and jsonb_array_length(items)=28) then raise exception 'Wrong actual quantities';end if;
 if jsonb_array_length(public.kream_galleria_factory_queue('galleria-yorkmills'))<>0 then raise exception 'Confirmed source remains';end if;
 perform public.kream_confirm_galleria_factory(batch,'galleria-yorkmills',tokens);
 begin perform public.kream_confirm_galleria_factory(gen_random_uuid(),'galleria-yorkmills',tokens);raise exception 'Duplicate accepted';exception when unique_violation then null;end;
 if (select count(*) from public.kream_galleria_factory_confirmations where source_id=src)<>1 then raise exception 'Duplicate history';end if;
 if (select count(*) from public.kream_finished_movements)<>before_count then raise exception 'Stock deducted twice';end if;
 select user_id into emp from public.kream_profiles where active and not access_blocked and role='employee' and not general_manager limit 1;
 delete from public.kream_memberships where user_id=emp;
 insert into public.kream_memberships(user_id,store_id) values(emp,'galleria-ktown');
 perform set_config('request.jwt.claim.sub',emp::text,true);
 begin perform public.kream_galleria_factory_queue('galleria-yorkmills');raise exception 'Unauthorized read';exception when insufficient_privilege then null;end;
 begin perform public.kream_confirm_galleria_factory(gen_random_uuid(),'galleria-yorkmills',tokens);raise exception 'Unauthorized confirm';exception when insufficient_privilege then null;end;
end $$;
set local role authenticated;
do $$begin
 if exists(select 1 from public.kream_galleria_factory_confirmations where store_id='galleria-yorkmills') then raise exception 'RLS leak';end if;
 begin insert into public.kream_galleria_factory_confirmations default values;raise exception 'Direct write permitted';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
