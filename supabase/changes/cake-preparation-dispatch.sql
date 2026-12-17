-- Paid pickup cakes use a separate shipment ledger: never create wholesale orders,
-- charge store settlement or debit finished inventory a second time.
create or replace function kream_private.is_pickup_cake(item jsonb) returns boolean language sql immutable set search_path='' as $$
 select coalesce(item->>'name','') ~* '(cake|케이크|케익|strawberry milk|honey milk|matcha strawberry|white christmas|matcha christmas|merry pup)' or (coalesce(item->>'name','')||' '||coalesce((select string_agg(o->>'value',' ') from jsonb_array_elements(coalesce(item->'options','[]')) o where o->>'label' ~* '(size|크기|사이즈)'),'')) ~* '[0-9]+[[:space:]]*(-[[:space:]]*)?(inch|in\y|인치|\\?\")';
$$;
revoke all on function kream_private.is_pickup_cake(jsonb) from public,anon;
grant execute on function kream_private.is_pickup_cake(jsonb) to authenticated,service_role;
create table public.kream_cake_shipments (
 source_order_id bigint primary key references public.kream_cake_reservations(source_order_id),
 store_id text not null references public.kream_stores(id),pickup_date date not null,
 source_hash text not null,revision bigint not null default 1,checks jsonb not null default '{}',
 finalized_items jsonb,finalized_at timestamptz,finalized_by uuid,finalized_name text,
 receipt_checks jsonb not null default '{}',receipt_note text not null default '',
 received_at timestamptz,received_by uuid,received_name text,
 updated_at timestamptz not null default now(),
 check(jsonb_typeof(checks)='object'),check(jsonb_typeof(receipt_checks)='object')
);
alter table public.kream_cake_shipments enable row level security;
revoke all on public.kream_cake_shipments from public,anon,authenticated;
grant select on public.kream_cake_shipments to authenticated;
create policy cake_shipment_read on public.kream_cake_shipments for select to authenticated using(kream_private.team_active() and (kream_private.can_factory_checklist() or kream_private.can_read_cake_reservation(store_id)));
create index cake_shipments_date_store on public.kream_cake_shipments(pickup_date,store_id);
-- A sorted lock order and optimistic revision prevent one worker overwriting another.
create or replace function public.kream_check_pickup_cakes(changes jsonb) returns void language plpgsql security definer set search_path='' as $$
declare r public.kream_cake_reservations; s public.kream_cake_shipments; ref record; ch jsonb; idx integer; qty integer; maxqty integer; nextchecks jsonb;
begin
 if not kream_private.can_factory_checklist() then raise exception 'CAKE_ACCESS_DENIED' using errcode='42501';end if;
 if jsonb_typeof(changes)<>'array' or jsonb_array_length(changes) not between 1 and 500 then raise exception 'CAKE_INVALID' using errcode='22023';end if;
 for ref in select distinct (j->>'source_order_id')::bigint id from jsonb_array_elements(changes) j order by id loop
  select * into r from public.kream_cake_reservations where source_order_id=ref.id for update;
  if not found or r.status not in ('processing','completed') or r.store_id is null then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
  select * into s from public.kream_cake_shipments where source_order_id=ref.id for update;
  if s.finalized_at is not null then raise exception 'CAKE_ALREADY_FINALIZED' using errcode='40001';end if;
  nextchecks=case when s.source_hash=r.content_hash then s.checks else '{}'::jsonb end;
  for ch in select j from jsonb_array_elements(changes) j where (j->>'source_order_id')::bigint=ref.id loop
   if ch->>'source_hash' is distinct from r.content_hash or (ch->>'revision')::bigint is distinct from coalesce(s.revision,0) then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
   idx=(ch->>'item_index')::integer;qty=(ch->>'quantity')::integer;
   if idx is null or idx<0 or idx>=jsonb_array_length(r.items) or not kream_private.is_pickup_cake(r.items->idx) or jsonb_typeof(ch->'checked')<>'boolean' then raise exception 'CAKE_INVALID' using errcode='22023';end if;
   maxqty=(r.items->idx->>'quantity')::integer;
   if qty is null or qty<0 or qty>maxqty then raise exception 'CAKE_INVALID' using errcode='22023';end if;
   nextchecks=jsonb_set(nextchecks,array[idx::text],jsonb_build_object('quantity',qty,'checked',(ch->>'checked')::boolean,'by',auth.uid(),'at',now()));
  end loop;
  insert into public.kream_cake_shipments(source_order_id,store_id,pickup_date,source_hash,checks) values(r.source_order_id,r.store_id,r.pickup_date,r.content_hash,nextchecks)
  on conflict(source_order_id) do update set store_id=excluded.store_id,pickup_date=excluded.pickup_date,source_hash=excluded.source_hash,checks=excluded.checks,revision=kream_cake_shipments.revision+1,updated_at=now();
 end loop;
end $$;
revoke all on function public.kream_check_pickup_cakes(jsonb) from public,anon;
grant execute on function public.kream_check_pickup_cakes(jsonb) to authenticated;
create or replace function public.kream_load_pickup_cakes(target_store text,target_date date,expected jsonb) returns void language plpgsql security definer set search_path='' as $$
declare r public.kream_cake_reservations;s public.kream_cake_shipments; ref jsonb; item jsonb; i integer; packed jsonb; vname text; ids bigint[];
begin
 if not kream_private.can_factory_checklist() then raise exception 'CAKE_ACCESS_DENIED' using errcode='42501';end if;
 if jsonb_typeof(expected)<>'array' or jsonb_array_length(expected) not between 1 and 500 then raise exception 'CAKE_INVALID' using errcode='22023';end if;
 select display_name into vname from public.kream_profiles where user_id=auth.uid();
 select array_agg((j->>'source_order_id')::bigint order by (j->>'source_order_id')::bigint) into ids from jsonb_array_elements(expected) j;
 -- Validate the entire destination/date snapshot, including newly arrived bookings.
 perform 1 from public.kream_cake_reservations where store_id=target_store and pickup_date=target_date order by source_order_id for update;
 if exists(select 1 from public.kream_cake_reservations booking where booking.store_id=target_store and booking.pickup_date=target_date and booking.status in ('processing','completed') and exists(select 1 from jsonb_array_elements(booking.items) j where kream_private.is_pickup_cake(j)) and not (booking.source_order_id=any(ids)) and not exists(select 1 from public.kream_cake_shipments shipment where shipment.source_order_id=booking.source_order_id and shipment.finalized_at is not null and shipment.source_hash=booking.content_hash)) then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
 for ref in select j from jsonb_array_elements(expected) j order by (j->>'source_order_id')::bigint loop
  select * into r from public.kream_cake_reservations where source_order_id=(ref->>'source_order_id')::bigint;
  select * into s from public.kream_cake_shipments where source_order_id=r.source_order_id for update;
  if r.source_order_id is null or r.store_id<>target_store or r.pickup_date<>target_date or r.status not in ('processing','completed') or r.content_hash is distinct from ref->>'source_hash' or s.source_hash is distinct from r.content_hash then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
  if s.finalized_at is not null then continue;end if; -- Same immutable booking already loaded: retry succeeds.
  if s.revision is distinct from (ref->>'revision')::bigint then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
  packed='[]';
  for item,i in select value,(ordinality-1)::integer from jsonb_array_elements(r.items) with ordinality loop
   if not kream_private.is_pickup_cake(item) or (item->>'quantity')::integer<=0 then continue;end if;
   if coalesce((s.checks->i::text->>'checked')::boolean,false) is not true then raise exception 'CAKE_UNCHECKED' using errcode='22023';end if;
   packed=packed||jsonb_build_array(jsonb_build_object('item_index',i,'name',item->>'name','options',coalesce(item->'options','[]'),'ordered',(item->>'quantity')::integer,'quantity',(s.checks->i::text->>'quantity')::integer,'order_number',r.order_number,'pickup_time',r.pickup_time,'customer_note',r.customer_note));
  end loop;
  update public.kream_cake_shipments set finalized_items=packed,finalized_at=now(),finalized_by=auth.uid(),finalized_name=vname,revision=revision+1,updated_at=now() where source_order_id=r.source_order_id;
 end loop;
end $$;
revoke all on function public.kream_load_pickup_cakes(text,date,jsonb) from public,anon;
grant execute on function public.kream_load_pickup_cakes(text,date,jsonb) to authenticated;
create or replace function public.kream_receive_pickup_cakes(source_order bigint,expected_revision bigint,actual jsonb,reason text default '',complete boolean default false) returns void language plpgsql security definer set search_path='' as $$
declare s public.kream_cake_shipments; item jsonb; qty integer; v_checks jsonb; diff boolean=false; vname text;
begin
 select * into s from public.kream_cake_shipments where source_order_id=source_order for update;
 if not kream_private.team_active() or not kream_private.can_read_cake_reservation(s.store_id) then raise exception 'CAKE_ACCESS_DENIED' using errcode='42501';end if;
 if complete and s.received_at is not null then return;end if;
 if s.finalized_at is null or s.received_at is not null or s.revision<>expected_revision then raise exception 'CAKE_SOURCE_CHANGED' using errcode='40001';end if;
 if jsonb_typeof(actual)<>'object' or length(coalesce(reason,''))>2000 then raise exception 'CAKE_INVALID' using errcode='22023';end if;
 v_checks=s.receipt_checks;
 for item in select j from jsonb_array_elements(s.finalized_items) j loop
  if not actual ? (item->>'item_index') then continue;end if;
  if actual->(item->>'item_index')='null'::jsonb then v_checks=v_checks-(item->>'item_index');continue;end if;
  qty=(actual->>(item->>'item_index'))::integer;
  if qty is null or qty<0 or qty>(item->>'quantity')::integer then raise exception 'CAKE_INVALID' using errcode='22023';end if;
  v_checks=jsonb_set(v_checks,array[item->>'item_index'],jsonb_build_object('quantity',qty,'by',auth.uid(),'at',now()));
 end loop;
 if complete then
  for item in select j from jsonb_array_elements(s.finalized_items) j loop
   if (item->>'quantity')::integer=0 then continue;end if;
   if not v_checks ? (item->>'item_index') then raise exception 'CAKE_UNCHECKED' using errcode='22023';end if;
   diff=diff or (v_checks->(item->>'item_index')->>'quantity')::integer<>(item->>'quantity')::integer;
  end loop;
  if s.store_id='midland' and diff and trim(coalesce(reason,''))='' then raise exception 'CAKE_REASON_REQUIRED' using errcode='22023';end if;
 end if;
 select display_name into vname from public.kream_profiles where user_id=auth.uid();
 update public.kream_cake_shipments set receipt_checks=v_checks,receipt_note=coalesce(reason,''),received_at=case when complete then now() end,received_by=case when complete then auth.uid() end,received_name=case when complete then vname end,revision=revision+1,updated_at=now() where source_order_id=source_order;
end $$;
revoke all on function public.kream_receive_pickup_cakes(bigint,bigint,jsonb,text,boolean) from public,anon;
grant execute on function public.kream_receive_pickup_cakes(bigint,bigint,jsonb,text,boolean) to authenticated;
do $$begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_cake_shipments') then alter publication supabase_realtime add table public.kream_cake_shipments;end if;
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_cake_reservations') then alter publication supabase_realtime add table public.kream_cake_reservations;end if;
end $$;
