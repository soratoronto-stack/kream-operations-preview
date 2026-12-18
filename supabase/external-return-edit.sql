begin;
alter table public.kream_external_returns add column revision bigint not null default 1,add column updated_at timestamptz,add column updated_by uuid references public.kream_profiles(user_id),add column updated_name text;
create table public.kream_external_return_edits(
 operation_id uuid primary key,return_id uuid not null references public.kream_external_returns(id),expected_revision bigint not null,result_revision bigint not null,
 payload jsonb not null,before_record jsonb not null,after_record jsonb not null,edited_by uuid not null references public.kream_profiles(user_id),edited_name text not null,edited_at timestamptz not null default now()
);
create index external_return_edits_return on public.kream_external_return_edits(return_id,result_revision);
alter table public.kream_external_return_edits enable row level security;
revoke all on public.kream_external_return_edits from public,anon,authenticated;
grant select on public.kream_external_return_edits to authenticated;
create policy external_return_edits_read on public.kream_external_return_edits for select to authenticated using(auth.uid() is not null and kream_private.external_return_access(before_record->>'recipient_key') and kream_private.external_return_access(after_record->>'recipient_key'));
create function kream_private.edit_external_return(return_id uuid,expected_revision bigint,operation_id uuid,payload jsonb) returns bigint language plpgsql security definer set search_path='' as $$
declare who uuid:=auth.uid(); old public.kream_external_returns; after_row public.kream_external_returns; prior public.kream_external_return_edits;
 key text:=payload->>'recipient_key'; dest text; body jsonb; canonical jsonb; actor text;
begin
 if who is null or operation_id is null or expected_revision is null or expected_revision<1 or not coalesce(kream_private.external_request_access(key),false) then raise exception 'Return access required' using errcode='42501';end if;
 if key is null or key not in ('galleria-ktown','galleria-yorkmills','pat','other') then raise exception 'Invalid return source' using errcode='22023';end if;
 dest:=case key when 'galleria-ktown' then 'K-town(G)' when 'galleria-yorkmills' then 'York Mills(G)' when 'pat' then 'PAT(M)' else btrim(payload->>'destination') end;
 if dest is null or length(dest) not between 1 and 160 or jsonb_typeof(payload->'items') is distinct from 'array' then raise exception 'Invalid return' using errcode='22023';end if;
 if jsonb_array_length(payload->'items') not between 1 and 200 then raise exception 'Invalid return items' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(payload->'items') i where coalesce(i->>'product_id','')='' or coalesce(i->>'quantity','') !~ '^[1-9][0-9]{0,5}$' or (i->>'quantity')::numeric>100000) then raise exception 'Invalid quantity' using errcode='22023';end if;
 if (select count(distinct i->>'product_id') from jsonb_array_elements(payload->'items') i)<>jsonb_array_length(payload->'items') then raise exception 'Duplicate item' using errcode='22023';end if;
 body:=jsonb_build_object('recipient_key',key,'destination',dest,'items',(select jsonb_agg(jsonb_build_object('product_id',i->>'product_id','quantity',(i->>'quantity')::integer) order by i->>'product_id') from jsonb_array_elements(payload->'items') i));
 perform pg_advisory_xact_lock(hashtextextended('external-return-edit:'||operation_id::text,0));
 select * into old from public.kream_external_returns r where r.id=return_id for update;
 if not found or not coalesce(kream_private.external_request_access(old.recipient_key),false) then raise exception 'Return access required' using errcode='42501';end if;
 select * into prior from public.kream_external_return_edits e where e.operation_id=edit_external_return.operation_id;
 if found then if prior.return_id=return_id and prior.edited_by=who and prior.payload=body and prior.expected_revision=expected_revision then return prior.result_revision;end if;raise exception 'Return operation changed' using errcode='40001';end if;
 if old.revision<>expected_revision then raise exception 'RETURN_CHANGED' using errcode='40001';end if;
 if jsonb_array_length(old.items)<>jsonb_array_length(payload->'items') or exists(select 1 from jsonb_array_elements(payload->'items') i where not exists(select 1 from jsonb_array_elements(old.items) x where x->>'product_id'=i->>'product_id')) then raise exception 'Return items changed' using errcode='22023';end if;
 select jsonb_agg(x||jsonb_build_object('quantity',(i->>'quantity')::integer) order by x->>'product_id') into canonical from jsonb_array_elements(old.items) x join jsonb_array_elements(payload->'items') i on i->>'product_id'=x->>'product_id';
 select display_name into actor from public.kream_profiles where user_id=who;
 update public.kream_external_returns r set recipient_key=key,destination=dest,items=canonical,revision=old.revision+1,updated_at=now(),updated_by=who,updated_name=coalesce(actor,'') where r.id=return_id returning * into after_row;
 insert into public.kream_external_return_edits(operation_id,return_id,expected_revision,result_revision,payload,before_record,after_record,edited_by,edited_name) values(operation_id,return_id,expected_revision,after_row.revision,body,to_jsonb(old),to_jsonb(after_row),who,coalesce(actor,''));
 return after_row.revision;
end $$;
revoke all on function kream_private.edit_external_return(uuid,bigint,uuid,jsonb) from public,anon,authenticated;
grant execute on function kream_private.edit_external_return(uuid,bigint,uuid,jsonb) to authenticated;
create function public.kream_edit_external_return(return_id uuid,expected_revision bigint,operation_id uuid,payload jsonb) returns bigint language sql security invoker set search_path='' as $$select kream_private.edit_external_return(return_id,expected_revision,operation_id,payload);$$;
revoke all on function public.kream_edit_external_return(uuid,bigint,uuid,jsonb) from public,anon;
grant execute on function public.kream_edit_external_return(uuid,bigint,uuid,jsonb) to authenticated;
commit;
