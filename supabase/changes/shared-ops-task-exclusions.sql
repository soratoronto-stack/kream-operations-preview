-- Shared-work exclusions are separate from store/order administrator permissions.
create table if not exists kream_private.ops_task_exclusions(
 user_id uuid primary key references public.kream_profiles(user_id),
 created_at timestamptz not null default now()
);
alter table kream_private.ops_task_exclusions enable row level security;
revoke all on kream_private.ops_task_exclusions from public,anon,authenticated;
insert into kream_private.ops_task_exclusions(user_id)
 select user_id from public.kream_profiles where display_name='훈재' and role='midland_owner'
 on conflict do nothing;

create or replace function kream_private.ops_eligible(who uuid default auth.uid()) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_profiles p where p.user_id=who and p.active and not coalesce(p.access_blocked,false)
 and not exists(select 1 from kream_private.ops_task_exclusions x where x.user_id=p.user_id)
 and (p.role in ('owner','manager','midland_owner') or p.role='factory' and p.store_manager
 or exists(select 1 from kream_private.ops_team_members m where m.user_id=p.user_id)));
$$;
revoke all on function kream_private.ops_eligible(uuid) from public,anon;
grant execute on function kream_private.ops_eligible(uuid) to authenticated;

-- Keep all other notification topics and the existing device registration.
update public.kream_push_subscriptions set topics=array_remove(topics,'ops_tasks'),updated_at=now()
 where user_id in(select user_id from kream_private.ops_task_exclusions) and 'ops_tasks'=any(topics);
