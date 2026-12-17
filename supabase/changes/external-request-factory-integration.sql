begin;
create or replace function kream_private.external_notifications_eligible(who uuid default auth.uid()) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_profiles p where p.user_id=who and p.active and not p.access_blocked and (p.role in ('owner','factory') or exists(select 1 from public.kream_memberships m where m.user_id=p.user_id and m.store_id in ('galleria-ktown','galleria-yorkmills'))));
$$;
revoke all on function kream_private.external_notifications_eligible(uuid) from public,anon;
grant execute on function kream_private.external_notifications_eligible(uuid) to authenticated;
create or replace function kream_private.external_request_access(dest_key text) returns boolean language sql stable security definer set search_path='' as $$
 select kream_private.external_notifications_eligible() or (dest_key in ('galleria-ktown','galleria-yorkmills') and kream_private.galleria_store_access(dest_key,false));
$$;
CREATE OR REPLACE FUNCTION kream_private.external_preparation_lines(ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not exists(select 1 from public.kream_profiles where user_id=auth.uid() and active and not access_blocked and role in ('owner','factory')) then raise exception 'Factory access required' using errcode='42501';end if;
 if coalesce(cardinality(ids),0)>500 then raise exception 'Too many shipments' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('order_id',e.id,'product_id',i->>'product_id','basis_quantity',(i->>'quantity')::numeric,
  'source_kind','external','source_version',md5(e.items::text||e.dispatch_date::text||e.status),
  'quantity',c.quantity,'revision',coalesce(c.revision,0),'checked',coalesce(c.checked and c.basis_quantity=(i->>'quantity')::numeric and c.source_version=md5(e.items::text||e.dispatch_date::text||e.status),false)) order by e.id,i->>'product_id'),'[]'::jsonb)
 from public.kream_external_dispatches e cross join lateral jsonb_array_elements(e.items) i
 left join public.kream_external_dispatch_checks c on c.order_id=e.id and c.product_id=i->>'product_id'
 where e.id=any(ids) and e.status='ready' and (i->>'quantity')::numeric>0
 );
end $function$;
create table public.kream_external_notifications(
 id uuid primary key default gen_random_uuid(),user_id uuid not null references public.kream_profiles(user_id),
 request_id uuid not null references public.kream_external_dispatches(id) on delete cascade,
 source_revision bigint not null,title text not null,body text not null,created_at timestamptz not null default now(),read_at timestamptz,
 unique(user_id,request_id,source_revision)
);
create index external_notifications_unread on public.kream_external_notifications(user_id,created_at desc) where read_at is null;
alter table public.kream_external_notifications enable row level security;
revoke all on public.kream_external_notifications from public,anon,authenticated;
grant select on public.kream_external_notifications to authenticated;
grant all on public.kream_external_notifications to service_role;
create policy external_notifications_own on public.kream_external_notifications for select to authenticated
 using(user_id=(select auth.uid()) and kream_private.external_notifications_eligible());
create function kream_private.notify_external_request() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status<>'ready' then
  update public.kream_external_notifications set read_at=coalesce(read_at,now()) where request_id=new.id and read_at is null;
  return new;
 end if;
 if tg_op='UPDATE' then
  if new.items is not distinct from old.items and new.dispatch_date=old.dispatch_date and new.destination=old.destination and new.note=old.note and old.status='ready' then return new;end if;
  update public.kream_external_notifications set read_at=coalesce(read_at,now()) where request_id=new.id and read_at is null;
 end if;
 insert into public.kream_external_notifications(user_id,request_id,source_revision,title,body)
 select p.user_id,new.id,new.revision,
 case when tg_op='INSERT' then '새 출고요청 / New dispatch request · ' else '출고요청 변경 / Dispatch request updated · ' end||new.destination,
 new.dispatch_date::text||' · '||jsonb_array_length(new.items)||'품목 / items · '||left(coalesce(new.recorded_name,'Staff'),120)
 from public.kream_profiles p where kream_private.external_notifications_eligible(p.user_id)
 on conflict do nothing;
 return new;
end $$;
revoke all on function kream_private.notify_external_request() from public,anon,authenticated;
create trigger notify_external_request after insert or update of items,dispatch_date,destination,note,status on public.kream_external_dispatches for each row execute function kream_private.notify_external_request();
create function public.kream_read_external_notifications(notification_ids uuid[]) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not kream_private.external_notifications_eligible() then raise insufficient_privilege;end if;
 if coalesce(cardinality(notification_ids),0)>200 then raise exception 'Too many notifications';end if;
 update public.kream_external_notifications set read_at=coalesce(read_at,now()) where user_id=auth.uid() and id=any(notification_ids);
end $$;
revoke all on function public.kream_read_external_notifications(uuid[]) from public,anon;
grant execute on function public.kream_read_external_notifications(uuid[]) to authenticated;
CREATE OR REPLACE FUNCTION public.kream_push_save(sub_endpoint text, sub_p256dh text, sub_auth text, sub_topics text[], sub_agent text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not kream_private.team_active() then raise exception 'Authentication required' using errcode='42501';end if;
 if sub_topics is not null and exists(select 1 from unnest(sub_topics) t where t not in ('external_requests','ops_tasks','order_missing','cash_missing','late_noshow','open_punch','requests','schedule_unpublished','factory_short','shift_reminder','clock_out','market','schedule_published','my_requests')) then raise exception 'Bad topic' using errcode='22023';end if;
 if 'ops_tasks'=any(sub_topics) and not kream_private.ops_eligible() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 insert into public.kream_push_subscriptions(user_id,endpoint,p256dh,auth,topics,user_agent) values(auth.uid(),sub_endpoint,sub_p256dh,sub_auth,coalesce(sub_topics,'{}'),coalesce(sub_agent,''))
 on conflict(endpoint) do update set user_id=auth.uid(),p256dh=excluded.p256dh,auth=excluded.auth,topics=excluded.topics,user_agent=excluded.user_agent,updated_at=now();
end$function$;
create or replace function public.kream_ops_push_plan() returns jsonb language sql stable security definer set search_path='' as $$
 select (select coalesce(jsonb_agg(jsonb_build_object('notification_id',n.id,'user_id',n.user_id,'key','ops-task:'||n.id,'topic','ops_tasks','title',n.title,'body',left(n.body,180),'url','https://ops.kreamtoronto.com/staff/?page=tasks&task='||n.task_id) order by n.created_at),'[]')
 from (select n.* from public.kream_ops_notifications n join public.kream_ops_tasks t on t.id=n.task_id
 where n.read_at is null and n.push_delivered_at is null and n.created_at>now()-interval '24 hours' and kream_private.ops_read(n.task_id,n.user_id)
 and (n.kind<>'deadline' or t.completed_at is null) and exists(select 1 from public.kream_push_subscriptions s where s.user_id=n.user_id and 'ops_tasks'=any(s.topics)) order by n.created_at limit 100) n) || coalesce((select jsonb_agg(jsonb_build_object('user_id',n.user_id,'key','external-request:'||n.id,'topic','external_requests','title',n.title,'body',left(n.body,180),'url','https://ops.kreamtoronto.com/staff/?page=galleriaRequests&request='||e.id::text)) from
 (select n.* from public.kream_external_notifications n join public.kream_profiles p on p.user_id=n.user_id
 where n.read_at is null and n.created_at>now()-interval '24 hours' and kream_private.external_notifications_eligible(p.user_id)
 and not exists(select 1 from public.kream_push_sent s where s.key='external-request:'||n.id)
 and exists(select 1 from public.kream_push_subscriptions s where s.user_id=n.user_id and 'external_requests'=any(s.topics))
 order by n.created_at limit 100) n join public.kream_external_dispatches e on e.id=n.request_id and e.status='ready'),'[]'::jsonb);
$$;
revoke all on function public.kream_ops_push_plan() from public,anon,authenticated;
grant execute on function public.kream_ops_push_plan() to service_role;
-- Only existing enabled factory devices gain the requested new notification topic.
update public.kream_push_subscriptions s set topics=array_append(s.topics,'external_requests'),updated_at=now()
from public.kream_profiles p where p.user_id=s.user_id and kream_private.external_notifications_eligible(p.user_id) and cardinality(s.topics)>0 and not ('external_requests'=any(s.topics));
do $$begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_external_notifications') then alter publication supabase_realtime add table public.kream_external_notifications;end if;
end $$;
commit;
