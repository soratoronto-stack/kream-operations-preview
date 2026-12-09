-- All members in the approved shared-work directory may read and discuss every project,
-- whether or not they are an assignee. Existing store/account permissions are untouched.
create or replace function kream_private.ops_read(task_key uuid,who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select kream_private.ops_eligible(who) and exists(select 1 from public.kream_ops_tasks t where t.id=task_key);
$$;
revoke all on function kream_private.ops_read(uuid,uuid) from public,anon;
grant execute on function kream_private.ops_read(uuid,uuid) to authenticated;
update public.kream_ops_tasks set share_all=true,revision=revision+1,updated_at=now(),
 updated_by=coalesce((select user_id from public.kream_profiles where role='owner' and active and not coalesce(access_blocked,false) order by user_id limit 1),updated_by),last_request_id=gen_random_uuid()
 where not share_all;
