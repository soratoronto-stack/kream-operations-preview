begin;
insert into public.kream_catalog(id,name_ko,name_en,category,subgroup,order_unit,unit_confirmed,active,production_team)
values
('montblanc-sourdough-set','몽블랑 사워도우 세트','Montblanc Sourdough Set','빵류','사워도우','Bag',true,true,'breads'),
('tiramisu-earl-grey','얼그레이 티라미수','Earl Grey Tiramisu','디저트','티라미수','EA',true,true,'desserts'),
('tiramisu-taro','타로 티라미수','Taro Tiramisu','디저트','티라미수','EA',true,true,'desserts'),
('dubai-crack-chocolate','크랙초코 두쫀쿠','Crack Chocolate Dubai Chewy Cookie','디저트','쿠키','EA',true,true,'cookies'),
('canned-tea-assorted','티 캔 골고루 · 맛 무관','Assorted Tea Cans · Any Flavor','원재료·음료','캔 음료','EA',true,true,null)
on conflict(id) do nothing;
update public.kream_catalog set name_ko='망고 코코 젤리 주스',name_en='Mango Coconut Jelly Juice · Canned Drink' where id='sheet-c5a9813f13' and (name_ko,name_en) is distinct from ('망고 코코 젤리 주스','Mango Coconut Jelly Juice · Canned Drink');
update public.kream_catalog set name_ko='크런치 쿠키세트 (4개입)',name_en='Crunchy Cookie Set (4 pcs)' where id='pantry-cookie-set' and (name_ko,name_en) is distinct from ('크런치 쿠키세트 (4개입)','Crunchy Cookie Set (4 pcs)');
select id,name_ko,name_en,category,subgroup,order_unit,unit_confirmed,active,production_team from public.kream_catalog where id in('montblanc-sourdough-set','tiramisu-earl-grey','tiramisu-taro','dubai-crack-chocolate','canned-tea-assorted','sheet-c5a9813f13','pantry-cookie-set');
commit;
update public.kream_catalog set unit_confirmed=true,production_team=coalesce(production_team,'desserts') where id='item-e6524dd6-4734-44fb-82ad-e3eca10c4cb9' and order_unit='EA';
