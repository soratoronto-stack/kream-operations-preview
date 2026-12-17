-- Existing browser notification permission is retained; no notification is sent by this migration.
create table kream_private.cake_alert_members(user_id uuid primary key references public.kream_profiles(user_id));
alter table kream_private.cake_alert_members enable row level security;
revoke all on kream_private.cake_alert_members from public,anon,authenticated;
insert into kream_private.cake_alert_members(user_id) select user_id from public.kream_profiles where display_name='Pr@pti123' and active and not access_blocked and role='factory';
create or replace function kream_private.cake_alert_eligible(target_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_profiles p where p.user_id=target_user and p.active and not p.access_blocked and p.role='factory' and (p.factory_manager or exists(select 1 from kream_private.cake_alert_members a where a.user_id=p.user_id)));
$$;
revoke all on function kream_private.cake_alert_eligible(uuid) from public,anon;
grant execute on function kream_private.cake_alert_eligible(uuid) to authenticated,service_role;
create or replace function kream_private.cake_alert_counts(clock_time timestamptz default now()) returns jsonb language sql stable security definer set search_path='' as $$
 with days as(select (clock_time at time zone 'America/Toronto')::date today),
 cakes as(select r.source_order_id,r.pickup_date,r.content_hash,coalesce((select sum((i->>'quantity')::integer) from jsonb_array_elements(r.items) i where kream_private.is_pickup_cake(i)),0) qty from public.kream_cake_reservations r,days d where r.pickup_date between d.today and d.today+1 and r.status in ('processing','completed'))
 select jsonb_build_object('today',d.today,'tomorrow',d.today+1,'today_count',coalesce(sum(c.qty) filter(where c.pickup_date=d.today),0),'tomorrow_count',coalesce(sum(c.qty) filter(where c.pickup_date=d.today+1),0),'digest',md5(coalesce(string_agg(c.source_order_id::text||':'||c.content_hash,',' order by c.source_order_id),''))) from days d left join cakes c on true group by d.today;
$$;
revoke all on function kream_private.cake_alert_counts(timestamptz) from public,anon,authenticated;
grant execute on function kream_private.cake_alert_counts(timestamptz) to service_role;
create or replace function public.kream_cake_alert_summary() returns jsonb language sql stable security definer set search_path='' as $$
 select case when kream_private.cake_alert_eligible(auth.uid()) then kream_private.cake_alert_counts() else null end;
$$;
revoke all on function public.kream_cake_alert_summary() from public,anon;
grant execute on function public.kream_cake_alert_summary() to authenticated;
CREATE OR REPLACE FUNCTION kream_private.cake_existing_push_plan()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select (select coalesce(jsonb_agg(jsonb_build_object('notification_id',n.id,'user_id',n.user_id,'key','ops-task:'||n.id,'topic','ops_tasks','title',n.title,'body',left(n.body,180),'url','https://ops.kreamtoronto.com/staff/?page=tasks&task='||n.task_id) order by n.created_at),'[]')
 from (select n.* from public.kream_ops_notifications n join public.kream_ops_tasks t on t.id=n.task_id
 where n.read_at is null and n.push_delivered_at is null and n.created_at>now()-interval '24 hours' and kream_private.ops_read(n.task_id,n.user_id)
 and (n.kind<>'deadline' or t.completed_at is null) and exists(select 1 from public.kream_push_subscriptions s where s.user_id=n.user_id and 'ops_tasks'=any(s.topics)) order by n.created_at limit 100) n) || coalesce((select jsonb_agg(jsonb_build_object('user_id',n.user_id,'key','external-request:'||n.id,'topic','external_requests','title',n.title,'body',left(n.body,180),'url','https://ops.kreamtoronto.com/staff/?page=galleriaRequests&request='||e.id::text)) from
 (select n.* from public.kream_external_notifications n join public.kream_profiles p on p.user_id=n.user_id
 where n.read_at is null and n.created_at>now()-interval '24 hours' and kream_private.external_notifications_eligible(p.user_id)
 and not exists(select 1 from public.kream_push_sent s where s.key='external-request:'||n.id)
 and exists(select 1 from public.kream_push_subscriptions s where s.user_id=n.user_id and 'external_requests'=any(s.topics))
 order by n.created_at limit 100) n join public.kream_external_dispatches e on e.id=n.request_id and e.status='ready'),'[]'::jsonb);
$function$;

revoke all on function kream_private.cake_existing_push_plan() from public,anon,authenticated;
grant execute on function kream_private.cake_existing_push_plan() to service_role;
create or replace function public.kream_ops_push_plan() returns jsonb language sql stable security definer set search_path='' as $$
 select kream_private.cake_existing_push_plan()||coalesce((select jsonb_agg(jsonb_build_object('user_id',p.user_id,'key','cake-prep:'||p.user_id||':'||(c->>'today')||':'||(c->>'digest'),'topic','cake_preparation','title','오늘 예약 케이크 '||(c->>'today_count')||'개 · 내일 '||(c->>'tomorrow_count')||'개','body','오늘과 내일 픽업 케이크 수량·크기·요청사항을 확인해 주세요.','url','https://ops.kreamtoronto.com/staff/?page=factoryreservations&pickup_date='||(c->>'tomorrow'))) from public.kream_profiles p cross join lateral (select kream_private.cake_alert_counts() c) counts where kream_private.cake_alert_eligible(p.user_id) and (now() at time zone 'America/Toronto')::time>='09:00' and ((c->>'today_count')::integer+(c->>'tomorrow_count')::integer)>0 and exists(select 1 from public.kream_push_subscriptions s where s.user_id=p.user_id and 'cake_preparation'=any(s.topics)) and not exists(select 1 from public.kream_push_sent sent where sent.key='cake-prep:'||p.user_id||':'||(c->>'today')||':'||(c->>'digest'))),'[]'::jsonb);
$$;
revoke all on function public.kream_ops_push_plan() from public,anon,authenticated;
grant execute on function public.kream_ops_push_plan() to service_role;
CREATE OR REPLACE FUNCTION public.kream_push_save(sub_endpoint text, sub_p256dh text, sub_auth text, sub_topics text[], sub_agent text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not kream_private.team_active() then raise exception 'Authentication required' using errcode='42501';end if;
 if sub_topics is not null and exists(select 1 from unnest(sub_topics) t where t not in ('cake_preparation','external_requests','ops_tasks','order_missing','cash_missing','late_noshow','open_punch','requests','schedule_unpublished','factory_short','shift_reminder','clock_out','market','schedule_published','my_requests')) then raise exception 'Bad topic' using errcode='22023';end if;
 if 'cake_preparation'=any(sub_topics) and not kream_private.cake_alert_eligible(auth.uid()) then raise exception 'CAKE_ACCESS_DENIED' using errcode='42501';end if;
 if 'ops_tasks'=any(sub_topics) and not kream_private.ops_eligible() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 insert into public.kream_push_subscriptions(user_id,endpoint,p256dh,auth,topics,user_agent) values(auth.uid(),sub_endpoint,sub_p256dh,sub_auth,coalesce(sub_topics,'{}'),coalesce(sub_agent,''))
 on conflict(endpoint) do update set user_id=auth.uid(),p256dh=excluded.p256dh,auth=excluded.auth,topics=excluded.topics,user_agent=excluded.user_agent,updated_at=now();
end$function$;

-- Enable the approved topic only on already enabled devices of the confirmed recipients.
update public.kream_push_subscriptions s set topics=array_append(s.topics,'cake_preparation'),updated_at=now() where kream_private.cake_alert_eligible(s.user_id) and cardinality(s.topics)>0 and not 'cake_preparation'=any(s.topics);

