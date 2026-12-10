-- Broadcast saved store baskets; existing basket RLS still limits each store's readers.
do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='kream_store_baskets') then
  alter publication supabase_realtime add table public.kream_store_baskets;
 end if;
end $$;
-- Private diagnostic trail: distinguish unsaved device edits from acknowledged server saves.
create table kream_private.basket_save_audit(
 id bigint generated always as identity primary key,
 basket_id uuid not null,store_id text not null,actor_id uuid,
 recorded_at timestamptz not null default clock_timestamp(),
 before_value jsonb,after_value jsonb not null
);
alter table kream_private.basket_save_audit enable row level security;
revoke all on kream_private.basket_save_audit from public,anon,authenticated;
create index basket_save_audit_basket_time on kream_private.basket_save_audit(basket_id,recorded_at desc);
create function kream_private.record_basket_save() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='INSERT' then
  insert into kream_private.basket_save_audit(basket_id,store_id,actor_id,after_value)
  values(new.id,new.store_id,auth.uid(),to_jsonb(new));
 elsif (old.items,old.note,old.delivery_date,old.submitted_order_id) is distinct from (new.items,new.note,new.delivery_date,new.submitted_order_id) then
  insert into kream_private.basket_save_audit(basket_id,store_id,actor_id,before_value,after_value)
  values(new.id,new.store_id,auth.uid(),to_jsonb(old),to_jsonb(new));
 end if;
 return new;
end $$;
revoke all on function kream_private.record_basket_save() from public,anon,authenticated;
create trigger shared_basket_save_audit after insert or update on public.kream_store_baskets
 for each row execute function kream_private.record_basket_save();
