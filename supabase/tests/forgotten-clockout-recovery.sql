begin;
do $$
declare c record;rid uuid;counted integer=0;before_cards jsonb;
begin
 select jsonb_agg(to_jsonb(t) order by id) into before_cards from public.kream_team_timecards t;
 for c in select t.* from public.kream_team_timecards t join public.kream_profiles p on p.user_id=t.user_id where t.clock_out is null and t.clock_in<now()-interval '18 hours' and p.active and not p.access_blocked loop
  perform set_config('request.jwt.claim.sub',c.user_id::text,true);rid=gen_random_uuid();
  perform public.kream_team_request_timecard_fix(rid,c.id,c.store_id,c.clock_in,c.clock_in+interval '7 hours',0,'Rollback recovery test');
  if not exists(select 1 from public.kream_team_timecard_requests where id=rid and status='pending') then raise exception 'Recovery request missing';end if;
  counted=counted+1;
 end loop;
 if counted<>6 then raise exception 'Expected six affected open records, found %',counted;end if;
 if before_cards is distinct from(select jsonb_agg(to_jsonb(t) order by id) from public.kream_team_timecards t) then raise exception 'Payroll changed before approval';end if;
 -- Verify records older than 31 days can be recovered without changing the original clock-in.
 select * into c from public.kream_team_timecards where clock_out is null limit 1;
 perform set_config('request.jwt.claim.sub',c.user_id::text,true);
 delete from public.kream_team_timecard_requests where timecard_id=c.id and reason='Rollback recovery test';
 update public.kream_team_timecards set clock_in=now()-interval '40 days' where id=c.id;
 perform public.kream_team_request_timecard_fix(gen_random_uuid(),c.id,c.store_id,now()-interval '40 days',now()-interval '40 days'+interval '7 hours',0,'Rollback old recovery');
 begin perform public.kream_team_request_timecard_fix(gen_random_uuid(),c.id,c.store_id,now()-interval '40 days',now(),0,'Rollback invalid duration');raise exception 'Invalid duration accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub',(select user_id::text from public.kream_profiles where user_id<>c.user_id and active and not access_blocked limit 1),true);
 begin perform public.kream_team_request_timecard_fix(gen_random_uuid(),c.id,c.store_id,c.clock_in,c.clock_in+interval '7 hours',0,'Wrong person');raise exception 'Cross-user accepted';exception when insufficient_privilege then null;end;
end $$;
rollback;
