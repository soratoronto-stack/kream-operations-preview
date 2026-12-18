create or replace function public.kream_schedule_overview_with_pending(p_week date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select kream_private.schedule_overview(p_week);
$$;
revoke all on function public.kream_schedule_overview_with_pending(date) from public,anon;
grant execute on function public.kream_schedule_overview_with_pending(date) to authenticated;
-- Older clients cannot render an unknown end time. Keep their existing projection safe.
create or replace function public.kream_schedule_overview(p_week date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_set(d,'{shifts}',coalesce((select jsonb_agg(v order by ord)
 from jsonb_array_elements(d->'shifts') with ordinality x(v,ord)
 where not coalesce((v->>'end_pending')::boolean,false)),'[]'::jsonb))
 from (select kream_private.schedule_overview(p_week) d) q;
$$;
