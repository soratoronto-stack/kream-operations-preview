-- English request notes support quantities, units and ordinary punctuation.
-- Normalize phone typography, not business wording; keep historical rows unchanged.
create or replace function kream_private.normalize_request_note(value text) returns text
language sql immutable security invoker set search_path='' as $$
 select replace(replace(replace(replace(replace(translate(translate(normalize(coalesce(value,''),NFKC),
 U&'\2018\2019\201C\201D\2010\2011\2012\2013\2014\2015\2212',
 $chars$''""-------$chars$),U&'\200B\200C\200D\FEFF',''),chr(13)||chr(10),chr(10)),chr(13),chr(10)),U&'\2028',chr(10)),U&'\2029',chr(10)),U&'\2022','-');
$$;
revoke all on function kream_private.normalize_request_note(text) from public,anon;
grant execute on function kream_private.normalize_request_note(text) to authenticated,service_role;
create or replace function kream_private.guard_request_note_language() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if tg_table_name='kream_orders' then
  if new.source_kind='factory' then return new;end if;
 end if;
 if tg_op='UPDATE' then
  if new.note is not distinct from old.note then return new;end if;
 end if;
 new.note:=kream_private.normalize_request_note(new.note);
 if new.note ~ (U&'[^ -~\00C0-\024F\1E00-\1EFF'||chr(9)||chr(10)||chr(13)||']') then
  raise exception 'ORDER_NOTE_ENGLISH_ONLY' using errcode='22023';
 end if;
 return new;
end $$;
revoke all on function kream_private.guard_request_note_language() from public,anon,authenticated;
