-- Item-level discussion, private photos and one reversible like per member.
alter table public.kream_ops_task_comments add column step_id text,add column step_title text not null default '';
alter table public.kream_ops_task_comments drop constraint kream_ops_task_comments_body_check;
alter table public.kream_ops_task_comments add constraint kream_ops_task_comments_body_check check(char_length(body)<=2000);
create index kream_ops_comments_step on public.kream_ops_task_comments(task_id,step_id,created_at);
create table public.kream_ops_comment_likes(
 comment_id uuid not null references public.kream_ops_task_comments(id) on delete cascade,
 user_id uuid not null references public.kream_profiles(user_id),liked boolean not null default true,created_at timestamptz not null default now(),primary key(comment_id,user_id)
);
create index kream_ops_likes_user on public.kream_ops_comment_likes(user_id);
alter table public.kream_ops_comment_likes enable row level security;
revoke all on public.kream_ops_comment_likes from public,anon,authenticated;
grant select on public.kream_ops_comment_likes to authenticated;
grant all on public.kream_ops_comment_likes to service_role;
create policy ops_likes_read on public.kream_ops_comment_likes for select to authenticated using(exists(select 1 from public.kream_ops_task_comments c where c.id=comment_id and kream_private.ops_read(c.task_id)));

create table public.kream_ops_comment_photos(
 id uuid primary key,task_id uuid not null references public.kream_ops_tasks(id) on delete cascade,
 author_id uuid not null references public.kream_profiles(user_id),comment_id uuid references public.kream_ops_task_comments(id) on delete cascade,
 object_path text not null unique,created_at timestamptz not null default now()
);
create index kream_ops_photos_task on public.kream_ops_comment_photos(task_id,comment_id);
create index kream_ops_photos_comment on public.kream_ops_comment_photos(comment_id);
create index kream_ops_photos_author on public.kream_ops_comment_photos(author_id);
alter table public.kream_ops_comment_photos enable row level security;
revoke all on public.kream_ops_comment_photos from public,anon,authenticated;
grant select on public.kream_ops_comment_photos to authenticated;
grant all on public.kream_ops_comment_photos to service_role;
create policy ops_photos_read on public.kream_ops_comment_photos for select to authenticated using(kream_private.ops_read(task_id) and (comment_id is not null or author_id=auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('kream-ops-photos','kream-ops-photos',false,2097152,array['image/jpeg']) on conflict(id) do nothing;
create or replace function kream_private.ops_photo_access(photo_path text,writing boolean default false) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.kream_ops_comment_photos p where p.object_path=photo_path and kream_private.ops_read(p.task_id)
 and case when writing then p.author_id=auth.uid() and p.comment_id is null else p.comment_id is not null or p.author_id=auth.uid() end);
$$;
revoke all on function kream_private.ops_photo_access(text,boolean) from public,anon;
grant execute on function kream_private.ops_photo_access(text,boolean) to authenticated;
create policy ops_photo_upload on storage.objects for insert to authenticated with check(bucket_id='kream-ops-photos' and kream_private.ops_photo_access(name,true));
create policy ops_photo_download on storage.objects for select to authenticated using(bucket_id='kream-ops-photos' and kream_private.ops_photo_access(name,false));
-- Only unused uploads can be removed by the uploading member. Posted discussion photos remain part of the record.
create policy ops_photo_remove_draft on storage.objects for delete to authenticated using(bucket_id='kream-ops-photos' and kream_private.ops_photo_access(name,true));

create or replace function public.kream_ops_reserve_photo(command_id uuid,task_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p public.kream_ops_comment_photos;
begin
 if not kream_private.ops_read(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if command_id is null then raise exception 'OPS_INVALID_PHOTO' using errcode='22023';end if;
 select * into p from public.kream_ops_comment_photos where id=command_id;
 if found then
  if p.task_id<>task_key or p.author_id<>auth.uid() then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
  return to_jsonb(p);
 end if;
 insert into public.kream_ops_comment_photos(id,task_id,author_id,object_path)
 values(command_id,task_key,auth.uid(),task_key::text||'/'||auth.uid()::text||'/'||command_id::text||'.jpg') returning * into p;
 return to_jsonb(p);
end$$;
create or replace function public.kream_ops_post_comment(command_id uuid,task_key uuid,step_key text,comment_body text,photo_keys uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.kream_ops_task_comments;t public.kream_ops_tasks;photo_count integer;step_label text='';
begin
 if not kream_private.ops_read(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 select * into t from public.kream_ops_tasks where id=task_key for update;
 if not kream_private.ops_read(task_key) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if command_id is null or char_length(coalesce(comment_body,''))>2000 or coalesce(cardinality(photo_keys),0)>4 or (coalesce(trim(comment_body),'')='' and coalesce(cardinality(photo_keys),0)=0) then raise exception 'OPS_INVALID_COMMENT' using errcode='22023';end if;
 select * into c from public.kream_ops_task_comments where request_id=command_id;
 if found then
  if c.author_id<>auth.uid() or c.task_id<>task_key then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
  return to_jsonb(c);
 end if;
 if step_key is not null then
  select x->>'label' into step_label from jsonb_array_elements(t.checklist) x where x->>'id'=step_key;
  if step_label is null then raise exception 'OPS_INVALID_STEP' using errcode='22023';end if;
 end if;
 perform 1 from public.kream_ops_comment_photos where id=any(photo_keys) order by id for update;
 select count(*) into photo_count from public.kream_ops_comment_photos p join storage.objects o on o.bucket_id='kream-ops-photos' and o.name=p.object_path
 where p.id=any(photo_keys) and p.task_id=task_key and p.author_id=auth.uid() and p.comment_id is null
 and coalesce(o.owner_id,o.owner::text)=auth.uid()::text and o.metadata->>'mimetype'='image/jpeg' and (o.metadata->>'size')::bigint between 1 and 2097152;
 if photo_count<>coalesce(cardinality(photo_keys),0) then raise exception 'OPS_PHOTO_NOT_READY' using errcode='22023';end if;
 insert into public.kream_ops_task_comments(request_id,task_id,author_id,body,step_id,step_title)
 values(command_id,task_key,auth.uid(),coalesce(trim(comment_body),''),step_key,coalesce(step_label,'')) returning * into c;
 update public.kream_ops_comment_photos set comment_id=c.id where id=any(photo_keys);
 perform kream_private.ops_notify(task_key,'comment',case when step_key is null then '새 진행 내용 / New update' else '항목 댓글 / Item comment: '||left(step_label,120) end||' · '||case when c.body='' then '사진 / Photo' else left(c.body,350) end);
 return to_jsonb(c);
end$$;
create or replace function public.kream_ops_like_summary(task_key uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select case when kream_private.ops_read(task_key) then coalesce((select jsonb_agg(jsonb_build_object('comment_id',c.id,'count',(select count(*) from public.kream_ops_comment_likes l where l.comment_id=c.id and l.liked),'liked',exists(select 1 from public.kream_ops_comment_likes l where l.comment_id=c.id and l.user_id=auth.uid() and l.liked))) from public.kream_ops_task_comments c where c.task_id=task_key),'[]') else '[]'::jsonb end;
$$;
create or replace function public.kream_ops_set_like(comment_key uuid,liked boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.kream_ops_task_comments;
begin
 select * into c from public.kream_ops_task_comments where id=comment_key for update;
 if not found or not kream_private.ops_read(c.task_id) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if liked is null then raise exception 'OPS_INVALID_LIKE' using errcode='22023';end if;
 if liked then insert into public.kream_ops_comment_likes(comment_id,user_id) values(c.id,auth.uid()) on conflict(comment_id,user_id) do update set liked=true;
 else update public.kream_ops_comment_likes set liked=false where comment_id=c.id and user_id=auth.uid();end if;
 return jsonb_build_object('comment_id',c.id,'count',(select count(*) from public.kream_ops_comment_likes where comment_id=c.id and kream_ops_comment_likes.liked),'liked',liked);
end$$;
revoke all on function public.kream_ops_reserve_photo(uuid,uuid),public.kream_ops_post_comment(uuid,uuid,text,text,uuid[]),public.kream_ops_like_summary(uuid),public.kream_ops_set_like(uuid,boolean) from public,anon;
grant execute on function public.kream_ops_reserve_photo(uuid,uuid),public.kream_ops_post_comment(uuid,uuid,text,text,uuid[]),public.kream_ops_like_summary(uuid),public.kream_ops_set_like(uuid,boolean) to authenticated;
do $$begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  alter publication supabase_realtime add table public.kream_ops_comment_likes;
  alter publication supabase_realtime add table public.kream_ops_comment_photos;
 end if;
end$$;
