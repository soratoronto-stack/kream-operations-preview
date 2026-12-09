-- Edit only one's own reply, with concurrency/retry protection and unchanged attachments/likes.
alter table public.kream_ops_task_comments
 add column revision bigint not null default 1,
 add column edited_at timestamptz,
 add column last_edit_request uuid;
create or replace function public.kream_ops_edit_comment(command_id uuid,comment_key uuid,comment_body text,expected_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.kream_ops_task_comments;body_text text;
begin
 select * into c from public.kream_ops_task_comments where id=comment_key for update;
 if not found or c.author_id<>auth.uid() or not kream_private.ops_read(c.task_id) then raise exception 'OPS_ACCESS_DENIED' using errcode='42501';end if;
 if command_id is null or comment_body is null or char_length(comment_body)>2000 then raise exception 'OPS_INVALID_COMMENT' using errcode='22023';end if;
 if c.last_edit_request=command_id then return to_jsonb(c);end if;
 if expected_revision is null or c.revision<>expected_revision then raise exception 'OPS_CHANGED' using errcode='40001';end if;
 body_text=trim(comment_body);
 if body_text='' and not exists(select 1 from public.kream_ops_comment_photos p where p.comment_id=c.id) then raise exception 'OPS_INVALID_COMMENT' using errcode='22023';end if;
 if body_text=c.body then return to_jsonb(c);end if;
 update public.kream_ops_task_comments set body=body_text,revision=revision+1,edited_at=now(),last_edit_request=command_id where id=c.id returning * into c;
 perform kream_private.ops_notify(c.task_id,'comment','댓글이 수정됐어요. / Comment edited: '||case when c.body='' then '사진 / Photo' else left(c.body,350) end);
 return to_jsonb(c);
end$$;
revoke all on function public.kream_ops_edit_comment(uuid,uuid,text,bigint) from public,anon;
grant execute on function public.kream_ops_edit_comment(uuid,uuid,text,bigint) to authenticated;
