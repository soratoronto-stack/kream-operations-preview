-- Read-only, minimal cross-store schedule dashboard. Existing timecard RLS is unchanged.
create table if not exists kream_private.schedule_overview_viewers (
 user_id uuid primary key references public.kream_profiles(user_id) on delete cascade
);
alter table kream_private.schedule_overview_viewers enable row level security;
revoke all on kream_private.schedule_overview_viewers from public,anon,authenticated;
do $$
begin
 if (select count(distinct display_name) from public.kream_profiles where display_name in ('정우','hana','나그네') and role='factory' and active and not coalesce(access_blocked,false))<>3 or (select count(*) from public.kream_profiles where display_name in ('정우','hana','나그네') and role='factory' and active and not coalesce(access_blocked,false))<>3 then
  raise exception 'Expected three verified active overview accounts';
 end if;
 insert into kream_private.schedule_overview_viewers(user_id)
 select user_id from public.kream_profiles where display_name in ('정우','hana','나그네') and role='factory' and active and not coalesce(access_blocked,false)
 on conflict do nothing;
end $$;

create or replace function kream_private.can_view_schedule_overview()
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists (
  select 1 from public.kream_profiles p where p.user_id=auth.uid() and p.active and not coalesce(p.access_blocked,false)
  and p.role<>'midland_owner'
  and (p.role in ('owner','general_manager') or coalesce(p.general_manager,false)
   or ((p.role='manager' or coalesce(p.store_manager,false)) and exists(select 1 from public.kream_memberships m where m.user_id=p.user_id and m.store_id in ('downtown','richmond-hill','finch')))
   or exists(select 1 from kream_private.schedule_overview_viewers v where v.user_id=p.user_id))
 );
$$;
create or replace function public.kream_can_view_schedule_overview()
returns boolean language sql stable security invoker set search_path='' as $$
 select kream_private.can_view_schedule_overview();
$$;

create or replace function kream_private.schedule_overview(p_week date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 v_now timestamptz:=now();
 v_today date:=(now() at time zone 'America/Toronto')::date;
 v_week date;
 v_shifts jsonb;
 v_attendance jsonb;
begin
 if not kream_private.can_view_schedule_overview() then raise exception 'Schedule overview access required' using errcode='42501'; end if;
 v_week:=date_trunc('week',coalesce(p_week,v_today)::timestamp)::date;
 if abs(v_week-v_today)>370 then raise exception 'Week outside supported range' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',s.id,'user_id',s.user_id,'name',coalesce(p.display_name,''),'store_id',s.store_id,
  'shift_date',s.shift_date,'start_min',s.start_min,'end_min',s.end_min
 ) order by s.shift_date,s.store_id,s.start_min,s.id),'[]'::jsonb) into v_shifts
 from public.kream_team_shifts s left join public.kream_profiles p on p.user_id=s.user_id
 where s.published and s.store_id in ('downtown','richmond-hill','finch')
 and (s.user_id is null or (p.active and not coalesce(p.access_blocked,false)))
 and (s.shift_date between v_week and v_week+6 or s.shift_date in (v_today,v_today-1));
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',tc.id,'user_id',tc.user_id,'name',p.display_name,'store_id',tc.store_id,
  'clock_in',tc.clock_in,'clock_out',tc.clock_out,
  'on_break',tc.clock_out is null and exists(select 1 from jsonb_array_elements(case when jsonb_typeof(tc.breaks)='array' then tc.breaks else '[]'::jsonb end) b where b->>'start' is not null and nullif(b->>'end','') is null),
  'stale',tc.clock_out is null and tc.clock_in<=v_now-interval '18 hours'
 ) order by tc.clock_in,tc.id),'[]'::jsonb) into v_attendance
 from public.kream_team_timecards tc join public.kream_profiles p on p.user_id=tc.user_id
 where tc.store_id in ('downtown','richmond-hill','finch') and p.active and not coalesce(p.access_blocked,false)
 and tc.clock_in<=v_now and (tc.clock_out is null or tc.clock_in >= (v_today::timestamp at time zone 'America/Toronto')
  or tc.clock_out >= (v_today::timestamp at time zone 'America/Toronto'));
 return jsonb_build_object('captured_at',v_now,'today',v_today,'week_start',v_week,'shifts',v_shifts,'attendance',v_attendance);
end $$;
create or replace function public.kream_schedule_overview(p_week date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select kream_private.schedule_overview(p_week);
$$;
revoke all on function kream_private.can_view_schedule_overview() from public,anon;
revoke all on function public.kream_can_view_schedule_overview() from public,anon;
revoke all on function kream_private.schedule_overview(date) from public,anon;
revoke all on function public.kream_schedule_overview(date) from public,anon;
grant execute on function kream_private.can_view_schedule_overview(),public.kream_can_view_schedule_overview(),kream_private.schedule_overview(date),public.kream_schedule_overview(date) to authenticated;
