import test from 'node:test';
import assert from 'node:assert/strict';
import {externalFavoriteIds,externalFavoriteProducts,externalDisplayProducts,externalAddQuantity,teaCanIds,externalSubgroupOrder,ASSORTED_TEA,CRACK_COOKIE} from '../external-favorites.mjs';
import {requestPayload,externalProductionOrders} from '../external-request-logic.mjs';
import {allocationTotals} from '../production.mjs';
test('all favorite identities resolve without changing original metadata or admitting unavailable products',()=>{
 const catalog=externalFavoriteIds.map(id=>({id,active:true,archived:false,category:'original',order_unit:'EA'}));
 const favorites=externalFavoriteProducts(catalog);
 assert.equal(favorites.length,41);assert.equal(new Set(externalFavoriteIds).size,41);
 favorites.forEach((p,i)=>assert.equal(p,catalog[i]));
 assert.equal(externalFavoriteProducts(catalog.map(p=>({...p,active:false}))).length,0);
 assert.equal(externalFavoriteProducts(catalog.map(p=>({...p,archived:true}))).length,0);
});
test('assorted tea precedes named tea choices and preserves a quantity-only request',()=>{
 const items=[{id:'cake'},{id:teaCanIds[0]},{id:ASSORTED_TEA,order_unit:'EA'},{id:teaCanIds[1]}];
 assert.deepEqual(externalDisplayProducts(items).map(p=>p.id),['cake',ASSORTED_TEA,teaCanIds[0],teaCanIds[1]]);
 assert.deepEqual(externalAddQuantity(items[2],12),{product_id:ASSORTED_TEA,quantity:12});
});
test('one piece plus one half-box persists and produces exactly 33 canonical pieces',()=>{
 const p={id:CRACK_COOKIE,active:true,name_ko:'크랙초코 두쫀쿠',name_en:'Crack Chocolate Dubai Chewy Cookie',order_unit:'EA',production_team:'cookies'};
 for(const lang of ['ko','en']){
 const displayed=externalDisplayProducts([p],lang);assert.equal(displayed.length,2);
 const added=displayed.map(x=>externalAddQuantity(x,1));assert.deepEqual(added.map(x=>x.quantity),[1,32]);
 assert.ok(added.every(x=>x.product_id===CRACK_COOKIE));
 const form={recipient_key:'bestco',date:'2026-12-16',items:[{product_id:p.id,quantity:added.reduce((n,x)=>n+x.quantity,0)}]};
 const payload=requestPayload(form);assert.equal(payload.items[0].quantity,33);
 const orders=externalProductionOrders([{id:'test',status:'ready',dispatch_date:form.date,...payload,items:payload.items.map(i=>({...i,order_unit:'EA'}))}],form.date);
 const totals=allocationTotals(orders,[p]);assert.equal(totals[0].quantity,33);assert.equal(totals[0].order_unit,'EA');
 assert.throws(()=>externalAddQuantity(displayed[1],4000));assert.throws(()=>externalAddQuantity(displayed[1],0));
 }
});

test('external dessert categories keep the requested seven priorities ahead of other groups',()=>{
 const old=[JSON.stringify(['디저트','아이스크림']),JSON.stringify(['빵류','기타빵류']),JSON.stringify(['디저트','쿠키'])];
 const order=externalSubgroupOrder(old);
 assert.deepEqual(order.slice(0,7).map(k=>JSON.parse(k)[1]),['홀케이크','레어 치즈케이크','푸딩','요거트 쇼트케이크','티라미수','미니 크루아상','쿠키']);
 assert.deepEqual(order.slice(7),old.slice(0,2));assert.equal(new Set(order).size,order.length);
});

test('favorites retain only assorted tea while named teas remain available in the full catalog',()=>{
 const teas=[ASSORTED_TEA,...teaCanIds].map(id=>({id,active:true,unit_confirmed:true,subgroup:'캔 음료',order_unit:'EA'}));
 assert.deepEqual(externalFavoriteProducts(teas).map(p=>p.id),[ASSORTED_TEA]);
 assert.deepEqual(externalDisplayProducts(teas).map(p=>p.id),[ASSORTED_TEA,...teaCanIds]);
});
