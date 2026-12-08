-- Shared work for approved store managers and the explicitly designated operations team.
-- Adds no ordering, HR, account-admin or Menu Display permissions.
create table if not exists kream_private.ops_team_members(user_id uuid primary key references public.kream_profiles(user_id));
alter table kream_private.ops_team_members enable row level security;
revoke all on kream_private.ops_team_members from public,anon,authenticated;
insert into kream_private.ops_team_members(user_id)
 select user_id from public.kream_profiles where role='owner' or display_name in ('hana','나그네','정우','정현이') on conflict do nothing;

create or replace function kream_private.ops_eligible(who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_profiles p where p.user_id=who and p.active and not coalesce(p.access_blocked,false)
 and (p.role in ('owner','manager','midland_owner') or p.role='factory' and p.store_manager
 or exists(select 1 from kream_private.ops_team_members m where m.user_id=p.user_id)));
$$;
create or replace function kream_private.ops_team(who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select kream_private.ops_eligible(who) and exists(select 1 from kream_private.ops_team_members where user_id=who);
$$;
revoke all on function kream_private.ops_eligible(uuid),kream_private.ops_team(uuid) from public,anon;
grant execute on function kream_private.ops_eligible(uuid),kream_private.ops_team(uuid) to authenticated;

create table public.kream_ops_tasks(
 id uuid primary key default gen_random_uuid(),request_id uuid not null unique,
 title text not null check(char_length(title) between 1 and 160),description text not null default '' check(char_length(description)<=4000),
 scope text not null default 'all' check(scope in('all','downtown','midland','richmond-hill','finch','factory','operations')),
 assignee_ids uuid[] not null check(cardinality(assignee_ids) between 1 and 20),watcher_ids uuid[] not null default '{}' check(cardinality(watcher_ids)<=30),
 share_all boolean not null default true,due_at timestamptz not null,
 reminder_keys text[] not null default array['day_before','same_day','one_hour'] check(reminder_keys <@ array['day_before','same_day','one_hour']),
 checklist jsonb not null default '[]' check(jsonb_typeof(checklist)='array' and jsonb_array_length(checklist)<=30),
 completed_at timestamptz,completed_by uuid references public.kream_profiles(user_id),
 created_by uuid not null references public.kream_profiles(user_id),updated_by uuid not null references public.kream_profiles(user_id),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 revision bigint not null default 1,reminder_version bigint not null default 1,reminder_changed_at timestamptz not null default now(),last_request_id uuid not null,
 check((completed_at is null)=(completed_by is null))
);
create index kream_ops_tasks_due on public.kream_ops_tasks(due_at) where completed_at is null;
create table public.kream_ops_task_comments(
 id uuid primary key default gen_random_uuid(),request_id uuid not null unique,task_id uuid not null references public.kream_ops_tasks(id) on delete cascade,
 author_id uuid not null references public.kream_profiles(user_id),body text not null check(char_length(body) between 1 and 2000),created_at timestamptz not null default now()
);
create index kream_ops_comments_task on public.kream_ops_task_comments(task_id,created_at,id);
create table public.kream_ops_task_events(
 id bigint generated always as identity primary key,task_id uuid not null references public.kream_ops_tasks(id) on delete cascade,
 actor_id uuid not null references public.kream_profiles(user_id),kind text not null check(kind in('created','updated','completed','reopened','comment')),
 title text not null,body text not null,created_at timestamptz not null default now()
);
create index kream_ops_events_task on public.kream_ops_task_events(task_id,created_at,id);
create table public.kream_ops_notifications(
 id uuid primary key default gen_random_uuid(),user_id uuid not null references public.kream_profiles(user_id),
 task_id uuid not null references public.kream_ops_tasks(id) on delete cascade,event_key text not null,
 kind text not null,title text not null,body text not null,created_at timestamptz not null default now(),read_at timestamptz,push_delivered_at timestamptz,
 unique(user_id,event_key)
);
create index kream_ops_notifications_user on public.kream_ops_notifications(user_id,created_at desc);
create index kream_ops_notifications_push on public.kream_ops_notifications(created_at) where read_at is null and push_delivered_at is null;
alter table public.kream_ops_tasks enable row level security;
alter table public.kream_ops_task_comments enable row level security;
alter table public.kream_ops_task_events enable row level security;
alter table public.kream_ops_notifications enable row level security;
revoke all on public.kream_ops_tasks,public.kream_ops_task_comments,public.kream_ops_task_events,public.kream_ops_notifications from public,anon,authenticated;
grant select on public.kream_ops_tasks,public.kream_ops_task_comments,public.kream_ops_task_events,public.kream_ops_notifications to authenticated;
grant all on public.kream_ops_tasks,public.kream_ops_task_comments,public.kream_ops_task_events,public.kream_ops_notifications to service_role;

create or replace function kream_private.ops_read(task_key uuid,who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select kream_private.ops_eligible(who) and exists(select 1 from public.kream_ops_tasks t where t.id=task_key
 and (t.share_all or t.created_by=who or who=any(t.assignee_ids) or who=any(t.watcher_ids)
 or exists(select 1 from public.kream_profiles p where p.user_id=who and p.role='owner')));
$$;
create or replace function kream_private.ops_edit(task_key uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select kream_private.ops_read(task_key) and exists(select 1 from public.kream_ops_tasks t where t.id=task_key
 and (t.created_by=auth.uid() or auth.uid()=any(t.assignee_ids) or kream_private.ops_team()));
$$;
revoke all on function kream_private.ops_read(uuid,uuid),kream_private.ops_edit(uuid) from public,anon;
grant execute on function kream_private.ops_read(uuid,uuid),kream_private.ops_edit(uuid) to authenticated;
create policy ops_tasks_read on public.kream_ops_tasks for select to authenticated using(kream_private.ops_read(id));
create policy ops_comments_read on public.kream_ops_task_comments for select to authenticated using(kream_private.ops_read(task_id));
create policy ops_events_read on public.kream_ops_task_events for select to authenticated using(kream_private.ops_read(task_id));
create policy ops_notifications_read on public.kream_ops_notifications for select to authenticated using(user_id=auth.uid() and kream_private.ops_read(task_id));

create or replace function kream_private.ops_notify(task_key uuid,event_kind text,event_body text) returns void
language plpgsql security definer set search_path='' as $$
declare t public.kream_ops_tasks;e bigint;actor_name text;
begin
 select * into t from public.kream_ops_tasks where id=task_key;
 select display_name into actor_name from public.kream_profiles where user_id=auth.uid();
 insert into public.kream_ops_task_events(task_id,actor_id,kind,title,body)
 values(t.id,auth.uid(),event_kind,t.title,event_body) returning id into e;
 insert into public.kream_ops_notifications(user_id,task_id,event_key,kind,title,body)
 select p.user_id,t.id,'event:'||e,event_kind,t.title,left(coalesce(actor_name,'Staff')||' · '||event_body,700)
 from public.kream_profiles p where p.user_id<>auth.uid() and kream_private.ops_read(t.id,p.user_id)
 on conflict do nothing;
end$$;
revoke all on function kream_private.ops_notify(uuid,text,text) from public,anon,authenticated;

create or replace function public.kream_ops_context() returns jsonb
language sql stable security definer set search_path='' as $$
 select case when not kream_private.ops_eligible() then jsonb_build_object('allowed',false)
 else jsonb_build_object('allowed',true,'operations',kream_private.ops_team(),
 'people',(select coalesce(jsonb_agg(jsonb_build_object('user_id',p.user_id,'name',p.display_name,'operations',kream_private.ops_team(p.user_id)) order by p.display_name),'[]') from public.kream_profiles p where kream_private.ops_eligible(p.user_id)),
 'unread',(select count(*) from public.kream_ops_notifications n where n.user_id=auth.uid() and n.read_at is null and kream_private.ops_read(n.task_id))) end;
$$;
create or replace function public.kream_ops_save_task(command_id uuid,task_key uuid,expected_revision bigint,task_title text,task_description text,task_scope text,deadline_date date,deadline_time time,assignees uuid[],watchers uuid[],reminders text[],steps jsonb,shared boolean default true)
returns jsonb language plpgsql security definer set search_path='' as $$
declare t public.kream_ops_tasks;deadline timestamptz;people uuid[];a uuid[];w uuid[];r text[];
begin
 if not kream_private.ops_eligible() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if command_id is null or task_title is null or char_length(trim(task_title)) not between 1 and 160 or char_length(coalesce(task_description,''))>4000 or task_scope is null or task_scope not in('all','downtown','midland','richmond-hill','finch','factory','operations') or deadline_date is null or deadline_time is null or shared is null then raise exception 'OPS_INVALID_TASK' using errcode='22023';end if;
 select coalesce(array_agg(distinct x),array[]::uuid[]) into a from unnest(assignees) x;
 select coalesce(array_agg(distinct x),array[]::uuid[]) into w from unnest(watchers) x;
 select coalesce(array_agg(distinct x),array[]::text[]) into r from unnest(reminders) x;
 if cardinality(a) not between 1 and 20 or cardinality(w)>30 or exists(select 1 from unnest(a||w) x where x is null or not kream_private.ops_eligible(x)) or not(r <@ array['day_before','same_day','one_hour']) then raise exception 'OPS_INVALID_PEOPLE' using errcode='22023';end if;
 if steps is null or jsonb_typeof(steps)<>'array' or jsonb_array_length(steps)>30 then raise exception 'OPS_INVALID_STEPS' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(steps) x where jsonb_typeof(x)<>'object' or coalesce(x->>'id','')='' or char_length(x->>'id')>80 or coalesce(trim(x->>'label'),'')='' or char_length(x->>'label')>200 or jsonb_typeof(x->'done') is distinct from 'boolean') or (select count(*)<>count(distinct x->>'id') from jsonb_array_elements(steps) x) then raise exception 'OPS_INVALID_STEPS' using errcode='22023';end if;
 deadline=(deadline_date+deadline_time) at time zone 'America/Toronto';
 if (deadline at time zone 'America/Toronto')<>(deadline_date+deadline_time) then raise exception 'OPS_INVALID_LOCAL_TIME' using errcode='22023';end if;
 if task_key is null then
  select * into t from public.kream_ops_tasks where request_id=command_id;
  if found then if t.created_by<>auth.uid() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;return to_jsonb(t);end if;
  insert into public.kream_ops_tasks(request_id,title,description,scope,due_at,assignee_ids,watcher_ids,reminder_keys,checklist,share_all,created_by,updated_by,last_request_id)
  values(command_id,trim(task_title),coalesce(task_description,''),task_scope,deadline,a,w,r,steps,shared,auth.uid(),auth.uid(),command_id) returning * into t;
  perform kream_private.ops_notify(t.id,'created','새 업무가 추가됐어요. / New task shared.');
 else
  if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
  select * into t from public.kream_ops_tasks where id=task_key for update;
  if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
  if t.last_request_id=command_id and t.updated_by=auth.uid() then return to_jsonb(t);end if;
  if expected_revision is null or t.revision<>expected_revision then raise exception 'OPS_CHANGED' using errcode='40001';end if;
  if t.completed_at is not null then raise exception 'OPS_COMPLETED' using errcode='22023';end if;
  update public.kream_ops_tasks set title=trim(task_title),description=coalesce(task_description,''),scope=task_scope,due_at=deadline,assignee_ids=a,watcher_ids=w,reminder_keys=r,checklist=steps,share_all=shared,
   reminder_version=reminder_version+case when due_at<>deadline or assignee_ids<>a or watcher_ids<>w or reminder_keys<>r then 1 else 0 end,
   reminder_changed_at=case when due_at<>deadline or assignee_ids<>a or watcher_ids<>w or reminder_keys<>r then now() else reminder_changed_at end,
   updated_at=now(),updated_by=auth.uid(),revision=revision+1,last_request_id=command_id where id=task_key returning * into t;
  update public.kream_ops_notifications set read_at=coalesce(read_at,now()) where task_id=t.id and kind='deadline' and push_delivered_at is null;
  perform kream_private.ops_notify(t.id,'updated','업무 내용·담당자·마감일이 변경됐어요. / Task details updated.');
 end if;
 return to_jsonb(t);
end$$;

create or replace function public.kream_ops_check_step(command_id uuid,task_key uuid,step_key text,checked boolean,expected_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare t public.kream_ops_tasks;new_steps jsonb;
begin
 if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 select * into t from public.kream_ops_tasks where id=task_key for update;
 if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if t.last_request_id=command_id and t.updated_by=auth.uid() then return to_jsonb(t);end if;
 if expected_revision is null or t.revision<>expected_revision then raise exception 'OPS_CHANGED' using errcode='40001';end if;
 if command_id is null or checked is null or t.completed_at is not null or not exists(select 1 from jsonb_array_elements(t.checklist) x where x->>'id'=step_key) then raise exception 'OPS_INVALID_STEP' using errcode='22023';end if;
 select jsonb_agg(case when x->>'id'=step_key then jsonb_set(x,'{done}',to_jsonb(checked)) else x end order by ord) into new_steps from jsonb_array_elements(t.checklist) with ordinality j(x,ord);
 update public.kream_ops_tasks set checklist=new_steps,revision=revision+1,updated_at=now(),updated_by=auth.uid(),last_request_id=command_id where id=task_key returning * into t;
 return to_jsonb(t);
end$$;
create or replace function public.kream_ops_complete_task(command_id uuid,task_key uuid,done boolean,expected_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare t public.kream_ops_tasks;
begin
 if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 select * into t from public.kream_ops_tasks where id=task_key for update;
 if not kream_private.ops_edit(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if t.last_request_id=command_id and t.updated_by=auth.uid() then return to_jsonb(t);end if;
 if expected_revision is null or t.revision<>expected_revision then raise exception 'OPS_CHANGED' using errcode='40001';end if;
 if command_id is null or done is null then raise exception 'OPS_INVALID_TASK' using errcode='22023';end if;
 if done and exists(select 1 from jsonb_array_elements(t.checklist) x where not (x->>'done')::boolean) then raise exception 'OPS_UNCHECKED' using errcode='22023';end if;
 update public.kream_ops_tasks set completed_at=case when done then now() end,completed_by=case when done then auth.uid() end,updated_at=now(),updated_by=auth.uid(),revision=revision+1,last_request_id=command_id where id=task_key returning * into t;
 if done then update public.kream_ops_notifications set read_at=coalesce(read_at,now()) where task_id=t.id and kind='deadline';end if;
 perform kream_private.ops_notify(t.id,case when done then 'completed' else 'reopened' end,case when done then '업무가 완료됐어요. / Task completed.' else '업무가 다시 진행 중이에요. / Task reopened.' end);
 return to_jsonb(t);
end$$;
create or replace function public.kream_ops_add_comment(command_id uuid,task_key uuid,comment_body text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.kream_ops_task_comments;
begin
 if not kream_private.ops_read(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if command_id is null or comment_body is null or char_length(trim(comment_body)) not between 1 and 2000 then raise exception 'OPS_INVALID_COMMENT' using errcode='22023';end if;
 select * into c from public.kream_ops_task_comments where request_id=command_id;
 if found then if c.author_id<>auth.uid() or c.task_id<>task_key then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;return to_jsonb(c);end if;
 insert into public.kream_ops_task_comments(request_id,task_id,author_id,body) values(command_id,task_key,auth.uid(),trim(comment_body)) returning * into c;
 perform kream_private.ops_notify(task_key,'comment','새 진행 내용 / New update: '||left(c.body,500));
 return to_jsonb(c);
end$$;
create or replace function public.kream_ops_read_notifications(notification_keys uuid[] default null,task_key uuid default null) returns void
language sql security definer set search_path='' as $$
 update public.kream_ops_notifications set read_at=coalesce(read_at,now()) where user_id=auth.uid() and read_at is null and kream_private.ops_read(task_id)
 and ((notification_keys is not null and id=any(notification_keys)) or (task_key is not null and task_id=task_key));
$$;

-- Durable deadline alerts, evaluated in Toronto time and deduplicated by task revision/stage/recipient.
create or replace function public.kream_ops_enqueue_reminders(check_time timestamptz default now()) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 insert into public.kream_ops_notifications(user_id,task_id,event_key,kind,title,body)
 select p,t.id,'deadline:'||t.id||':'||t.reminder_version||':'||stage.key,'deadline',t.title,
  case stage.key when 'day_before' then '내일 마감 / Due tomorrow' when 'same_day' then '오늘 마감 / Due today' else '1시간 뒤 마감 / Due in 1 hour' end||' · '||to_char(t.due_at at time zone 'America/Toronto','MM/DD HH24:MI')
 from public.kream_ops_tasks t
 cross join lateral (values
  ('day_before',(((t.due_at at time zone 'America/Toronto')::date-1)+time '09:00') at time zone 'America/Toronto'),
  ('same_day',(((t.due_at at time zone 'America/Toronto')::date)+time '09:00') at time zone 'America/Toronto'),
  ('one_hour',t.due_at-interval '1 hour')) stage(key,at_time)
 cross join lateral (select distinct x as p from unnest(t.assignee_ids||t.watcher_ids) x) recipients
 where t.completed_at is null and stage.key=any(t.reminder_keys) and stage.at_time<=check_time and stage.at_time>check_time-interval '24 hours'
 and stage.at_time>=t.reminder_changed_at and check_time<=t.due_at and kream_private.ops_read(t.id,p)
 on conflict do nothing;
 get diagnostics n=row_count;return n;
end$$;
create or replace function public.kream_ops_push_plan() returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('notification_id',n.id,'user_id',n.user_id,'key','ops-task:'||n.id,'topic','ops_tasks','title',n.title,'body',left(n.body,180),'url','https://ops.kreamtoronto.com/staff/?page=tasks&task='||n.task_id) order by n.created_at),'[]')
 from (select n.* from public.kream_ops_notifications n join public.kream_ops_tasks t on t.id=n.task_id
 where n.read_at is null and n.push_delivered_at is null and n.created_at>now()-interval '24 hours' and kream_private.ops_read(n.task_id,n.user_id)
 and (n.kind<>'deadline' or t.completed_at is null) and exists(select 1 from public.kream_push_subscriptions s where s.user_id=n.user_id and 'ops_tasks'=any(s.topics)) order by n.created_at limit 100) n;
$$;
create or replace function public.kream_ops_push_delivered(notification_key uuid) returns void
language sql security definer set search_path='' as $$ update public.kream_ops_notifications set push_delivered_at=now() where id=notification_key $$;
revoke all on function public.kream_ops_context(),public.kream_ops_save_task(uuid,uuid,bigint,text,text,text,date,time,uuid[],uuid[],text[],jsonb,boolean),public.kream_ops_check_step(uuid,uuid,text,boolean,bigint),public.kream_ops_complete_task(uuid,uuid,boolean,bigint),public.kream_ops_add_comment(uuid,uuid,text),public.kream_ops_read_notifications(uuid[],uuid) from public,anon;
grant execute on function public.kream_ops_context(),public.kream_ops_save_task(uuid,uuid,bigint,text,text,text,date,time,uuid[],uuid[],text[],jsonb,boolean),public.kream_ops_check_step(uuid,uuid,text,boolean,bigint),public.kream_ops_complete_task(uuid,uuid,boolean,bigint),public.kream_ops_add_comment(uuid,uuid,text),public.kream_ops_read_notifications(uuid[],uuid) to authenticated;
revoke all on function public.kream_ops_enqueue_reminders(timestamptz),public.kream_ops_push_plan(),public.kream_ops_push_delivered(uuid) from public,anon,authenticated;
grant execute on function public.kream_ops_enqueue_reminders(timestamptz),public.kream_ops_push_plan(),public.kream_ops_push_delivered(uuid) to service_role;

-- Existing subscribed managers/operations members receive the new, requested work topic.
update public.kream_push_subscriptions set topics=array_append(topics,'ops_tasks'),updated_at=now() where kream_private.ops_eligible(user_id) and not ('ops_tasks'=any(topics));
create or replace function public.kream_push_save(sub_endpoint text,sub_p256dh text,sub_auth text,sub_topics text[],sub_agent text default '') returns void
language plpgsql security definer set search_path='' as $$
begin
 if not kream_private.team_active() then raise exception 'Authentication required' using errcode='42501';end if;
 if sub_topics is not null and exists(select 1 from unnest(sub_topics) t where t not in ('ops_tasks','order_missing','cash_missing','late_noshow','open_punch','requests','schedule_unpublished','factory_short','shift_reminder','clock_out','market','schedule_published','my_requests')) then raise exception 'Bad topic' using errcode='22023';end if;
 if 'ops_tasks'=any(sub_topics) and not kream_private.ops_eligible() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 insert into public.kream_push_subscriptions(user_id,endpoint,p256dh,auth,topics,user_agent) values(auth.uid(),sub_endpoint,sub_p256dh,sub_auth,coalesce(sub_topics,'{}'),coalesce(sub_agent,''))
 on conflict(endpoint) do update set user_id=auth.uid(),p256dh=excluded.p256dh,auth=excluded.auth,topics=excluded.topics,user_agent=excluded.user_agent,updated_at=now();
end$$;

-- Reuse the existing authenticated push runner every five minutes; also maintain the inbox if Web Push is unavailable.
select cron.schedule('kream-ops-task-reminders','* * * * *','select public.kream_ops_enqueue_reminders();');
do $$begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_ops_tasks') then alter publication supabase_realtime add table public.kream_ops_tasks;end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_ops_task_comments') then alter publication supabase_realtime add table public.kream_ops_task_comments;end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_ops_notifications') then alter publication supabase_realtime add table public.kream_ops_notifications;end if;
 end if;
end$$;
