begin;
create table public.kream_external_returns(
 id uuid primary key, return_date date not null, recipient_key text not null check(recipient_key in ('galleria-ktown','galleria-yorkmills','pat','other')),
 destination text not null check(length(destination) between 1 and 160),items jsonb not null check(jsonb_typeof(items)='array' and jsonb_array_length(items) between 1 and 200),
 note text not null default '' check(length(note)<=2000),recorded_by uuid not null references public.kream_profiles(user_id),recorded_name text not null,
 created_at timestamptz not null default now(),request_payload jsonb not null
);
create index external_returns_date on public.kream_external_returns(return_date desc,created_at desc);
alter table public.kream_external_returns enable row level security;
revoke all on public.kream_external_returns from public,anon,authenticated;
grant select on public.kream_external_returns to authenticated;
create function kream_private.external_return_access(dest_key text) returns boolean language sql stable security definer set search_path='' as $$select auth.uid() is not null and kream_private.external_request_access(dest_key);$$;
revoke all on function kream_private.external_return_access(text) from public,anon;
grant execute on function kream_private.external_return_access(text) to authenticated;
create policy external_returns_read on public.kream_external_returns for select to authenticated using(auth.uid() is not null and kream_private.external_return_access(recipient_key));
create function kream_private.save_external_return(request_id uuid,payload jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare who uuid:=auth.uid(); key text:=payload->>'recipient_key'; dest text; day date; canonical jsonb; body jsonb; prior public.kream_external_returns; actor text;
begin
 if who is null or not coalesce(kream_private.external_request_access(key),false) then raise exception 'Return access required' using errcode='42501';end if;
 if key is null or key not in ('galleria-ktown','galleria-yorkmills','pat','other') or request_id is null then raise exception 'Invalid return source' using errcode='22023';end if;
 dest:=case key when 'galleria-ktown' then 'K-town(G)' when 'galleria-yorkmills' then 'York Mills(G)' when 'pat' then 'PAT(M)' else btrim(payload->>'destination') end;
 if dest is null or length(dest) not between 1 and 160 or coalesce(payload->>'date','') !~ '^\d{4}-\d{2}-\d{2}$' or length(coalesce(payload->>'note',''))>2000 then raise exception 'Invalid return' using errcode='22023';end if;
 day:=(payload->>'date')::date;
 if jsonb_typeof(payload->'items') is distinct from 'array' then raise exception 'Invalid return items' using errcode='22023';end if;
 if jsonb_array_length(payload->'items') not between 1 and 200 then raise exception 'Invalid return items' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(payload->'items') i where coalesce(i->>'product_id','')='' or coalesce(i->>'quantity','') !~ '^[1-9][0-9]{0,5}$' or (i->>'quantity')::numeric>100000) then raise exception 'Invalid quantity' using errcode='22023';end if;
 if (select count(distinct i->>'product_id') from jsonb_array_elements(payload->'items') i)<>jsonb_array_length(payload->'items') then raise exception 'Duplicate item' using errcode='22023';end if;
 body:=jsonb_build_object('date',day,'recipient_key',key,'destination',dest,'note',btrim(coalesce(payload->>'note','')),'items',(select jsonb_agg(jsonb_build_object('product_id',i->>'product_id','quantity',(i->>'quantity')::integer) order by i->>'product_id') from jsonb_array_elements(payload->'items') i));
 perform pg_advisory_xact_lock(hashtextextended('external-return:'||request_id::text,0));
 select * into prior from public.kream_external_returns r where r.id=request_id;
 if found then if prior.recorded_by=who and prior.request_payload=body then return request_id;end if;raise exception 'Return request changed' using errcode='40001';end if;
 select jsonb_agg(jsonb_build_object('product_id',p.id,'name_ko',p.name_ko,'name_en',p.name_en,'order_unit',p.order_unit,'quantity',(i->>'quantity')::integer) order by p.id) into canonical
 from jsonb_array_elements(payload->'items') i join public.kream_catalog p on p.id=i->>'product_id'
 where p.active and not coalesce(p.archived,false) and regexp_replace(coalesce(p.category,''),'[\s·.ㆍ&]','','g') not in ('키친발주','포장소모품');
 if canonical is null or jsonb_array_length(canonical)<>jsonb_array_length(payload->'items') then raise exception 'Invalid catalog item' using errcode='22023';end if;
 select display_name into actor from public.kream_profiles where user_id=who;
 insert into public.kream_external_returns(id,return_date,recipient_key,destination,items,note,recorded_by,recorded_name,request_payload)
 values(request_id,day,key,dest,canonical,body->>'note',who,coalesce(actor,''),body);
 return request_id;
end $$;
revoke all on function kream_private.save_external_return(uuid,jsonb) from public,anon,authenticated;
grant execute on function kream_private.save_external_return(uuid,jsonb) to authenticated;
create function public.kream_save_external_return(request_id uuid,payload jsonb) returns uuid language sql security invoker set search_path='' as $$select kream_private.save_external_return(request_id,payload);$$;
revoke all on function public.kream_save_external_return(uuid,jsonb) from public,anon;
grant execute on function public.kream_save_external_return(uuid,jsonb) to authenticated;
comment on table public.kream_external_returns is 'Independent return log. No dispatch, production, stock or settlement triggers.';
commit;
