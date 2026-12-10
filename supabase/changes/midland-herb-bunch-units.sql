-- Only future Midland order snapshots use bunches for fresh rosemary and thyme.
-- Shared catalog, quantities and existing order snapshots remain unchanged.
create or replace function kream_private.store_order_unit(store_key text,product_key text,default_unit text)
returns text language sql immutable set search_path='' as $$
 select case
 when store_key='midland' and product_key=any(array['sheet-6b786970e9','sheet-abd4a4facb']) then 'Bunch'
 when store_key='midland' and product_key=any(array['matcha','sheet-0a6b73a380','sheet-89a1767698','sheet-3202c56fb4','sheet-aaa7b432fb','sheet-4a235a08fc','midland-sheet-taro-base-1kg','midland-sheet-tiramisu-latte-base']) then '1kg / Bottle'
 else default_unit end;
$$;
revoke all on function kream_private.store_order_unit(text,text,text) from public,anon,authenticated;
