create or replace function public.kream_team_request_timecard_fix(request_id uuid,target_timecard uuid,target_store text,want_in timestamptz,want_out timestamptz,want_break integer,why text) returns void
language plpgsql security definer set search_path='' as $$
declare c public.kream_team_timecards;
begin
 if not kream_private.team_active() or auth.uid() is null then raise exception 'Authentication required' using errcode='42501';end if;
 if target_timecard is not null then
  select * into c from public.kream_team_timecards where id=target_timecard;
  if c.id is null or c.user_id<>auth.uid() or c.store_id<>target_store then raise exception 'Not your timecard' using errcode='42501';end if;
 end if;
 if not exists(select 1 from public.kream_memberships where user_id=auth.uid() and store_id=target_store) and not(c.id is not null and c.clock_out is null) then raise exception 'Not on this store' using errcode='42501';end if;
 -- An employee may recover their own still-open record even after the normal 31-day window.
 -- Its original clock-in stays unchanged. Payroll is updated only after manager approval.
 if want_in is null or want_in>now() or (want_in<now()-interval '31 days' and not(c.id is not null and c.clock_out is null and want_in=c.clock_in and want_out is not null)) then raise exception 'Only the last 31 days' using errcode='22023';end if;
 if want_out is not null and (want_out<=want_in or want_out-want_in>=interval '18 hours' or want_out>now()) then raise exception 'Invalid clock-out time' using errcode='22023';end if;
 if exists(select 1 from public.kream_team_timecard_requests where user_id=auth.uid() and status='pending' and timecard_id=target_timecard) then raise exception 'Fix already requested' using errcode='22023';end if;
 insert into public.kream_team_timecard_requests(id,timecard_id,user_id,store_id,new_in,new_out,break_min,reason) values(request_id,target_timecard,auth.uid(),target_store,want_in,want_out,coalesce(want_break,0),why) on conflict(id) do nothing;
end $$;
