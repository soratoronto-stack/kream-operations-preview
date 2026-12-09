-- Personal work is readable only by its creator, including comments/photos/events/alerts.
-- Existing shared work remains shared. Visibility is fixed on creation to avoid exposing
-- an existing private discussion or implying old shared notifications can be recalled.
create or replace function kream_private.ops_read(task_key uuid,who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select kream_private.ops_eligible(who) and exists(select 1 from public.kream_ops_tasks t
 where t.id=task_key and (t.share_all or t.created_by=who));
$$;
revoke all on function kream_private.ops_read(uuid,uuid) from public,anon;
grant execute on function kream_private.ops_read(uuid,uuid) to authenticated;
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
 if not shared and (a is distinct from array[auth.uid()] or cardinality(w)<>0) then raise exception 'OPS_PRIVATE_PEOPLE' using errcode='22023';end if;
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
  if t.share_all<>shared then raise exception 'OPS_VISIBILITY_FIXED' using errcode='22023';end if;
  if t.completed_at is not null then raise exception 'OPS_COMPLETED' using errcode='22023';end if;
  update public.kream_ops_tasks set title=trim(task_title),description=coalesce(task_description,''),scope=task_scope,due_at=deadline,assignee_ids=a,watcher_ids=w,reminder_keys=r,checklist=steps,share_all=shared,
   reminder_version=reminder_version+case when due_at<>deadline or assignee_ids<>a or watcher_ids<>w or reminder_keys<>r then 1 else 0 end,
   reminder_changed_at=case when due_at<>deadline or assignee_ids<>a or watcher_ids<>w or reminder_keys<>r then now() else reminder_changed_at end,
   updated_at=now(),updated_by=auth.uid(),revision=revision+1,last_request_id=command_id where id=task_key returning * into t;
  update public.kream_ops_notifications set read_at=coalesce(read_at,now()) where task_id=t.id and kind='deadline' and push_delivered_at is null;
  perform kream_private.ops_notify(t.id,'updated','업무 내용·담당자·마감목표일이 변경됐어요. / Task details updated.');
 end if;
 return to_jsonb(t);
end$$;
revoke all on function public.kream_ops_save_task(uuid,uuid,bigint,text,text,text,date,time,uuid[],uuid[],text[],jsonb,boolean) from public,anon;
grant execute on function public.kream_ops_save_task(uuid,uuid,bigint,text,text,text,date,time,uuid[],uuid[],text[],jsonb,boolean) to authenticated;
