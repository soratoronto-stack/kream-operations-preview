create table if not exists kream_private.schedule_pending_ends (
 id uuid primary key default gen_random_uuid(),
 store_id text not null references public.kream_stores(id),
 user_id uuid not null references public.kream_profiles(user_id),
 shift_date date not null,
 start_min integer not null check(start_min between 0 and 1439),
 created_by uuid references public.kream_profiles(user_id),
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 constraint schedule_pending_end_store check(store_id in ('downtown','richmond-hill','finch')),
 unique(store_id,user_id,shift_date,start_min)
);
alter table kream_private.schedule_pending_ends enable row level security;
revoke all on kream_private.schedule_pending_ends from public,anon,authenticated;
CREATE OR REPLACE FUNCTION kream_private.schedule_overview(p_week date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  'id',s.id,'user_id',s.user_id,'name',coalesce(p.display_name,case when s.user_id is null and s.note like '미가입 직원:%' then btrim(substr(s.note,char_length('미가입 직원:')+1)) else '' end),'unregistered',(s.user_id is null and s.note like '미가입 직원:%'),'store_id',s.store_id,
  'shift_date',s.shift_date,'start_min',s.start_min,'end_min',s.end_min
 ) order by s.shift_date,s.store_id,s.start_min,s.id),'[]'::jsonb) into v_shifts
 from public.kream_team_shifts s left join public.kream_profiles p on p.user_id=s.user_id
 where s.published and s.store_id in ('downtown','richmond-hill','finch')
 and (s.user_id is null or (p.active and not coalesce(p.access_blocked,false)))
 and (s.shift_date between v_week and v_week+6 or s.shift_date in (v_today,v_today-1));
 -- An unconfirmed end time is display-only until resolved; never fabricate payable/scheduled hours.
 v_shifts:=v_shifts||coalesce((select jsonb_agg(jsonb_build_object(
  'id',s.id,'user_id',s.user_id,'name',p.display_name,'store_id',s.store_id,
  'shift_date',s.shift_date,'start_min',s.start_min,'end_min',null,'end_pending',true,'unregistered',false
 ) order by s.shift_date,s.store_id,s.start_min,s.id)
 from kream_private.schedule_pending_ends s join public.kream_profiles p on p.user_id=s.user_id
 where s.resolved_at is null and p.active and not coalesce(p.access_blocked,false)
 and (s.shift_date between v_week and v_week+6 or s.shift_date=v_today)),'[]'::jsonb);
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
end $function$

