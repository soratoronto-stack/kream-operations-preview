-- Update shared-work notification wording without changing dates, recipients or reminder timing.
do $$declare fn regprocedure;definition text;begin
 foreach fn in array array[
  'public.kream_ops_save_task(uuid,uuid,bigint,text,text,text,date,time,uuid[],uuid[],text[],jsonb,boolean)'::regprocedure,
  'public.kream_ops_enqueue_reminders(timestamptz)'::regprocedure
 ] loop
  definition=pg_get_functiondef(fn);
  definition=replace(definition,'업무 내용·담당자·마감일이 변경됐어요. / Task details updated.','업무 내용·담당자·마감목표일이 변경됐어요. / Task details updated.');
  definition=replace(definition,'내일 마감 / Due tomorrow','내일 마감목표일 / Target date tomorrow');
  definition=replace(definition,'오늘 마감 / Due today','오늘 마감목표일 / Target date today');
  definition=replace(definition,'1시간 뒤 마감 / Due in 1 hour','1시간 뒤 마감목표일 / Target time in 1 hour');
  execute definition;
 end loop;
end$$;
