import test from 'node:test';
import assert from 'node:assert/strict';
import {externalDubaiFlavors,externalRequestProducts,externalRequestInput,externalRequestTotal,externalPieceProduct,externalRequestFavorites,externalTeaOrder,externalRelatedOrder} from '../external-cookie-options.mjs';
import {requestPayload,externalProductionOrders} from '../external-request-logic.mjs';
import {displayQuantity,inputQuantity} from '../packing.mjs';
const flavors=externalDubaiFlavors.map(id=>({id,name_ko:id,name_en:id,category:'디저트',subgroup:'쿠키',order_unit:'EA',active:true,unit_confirmed:true}));
const other=id=>({id,name_ko:id,name_en:id,category:'디저트',subgroup:'쿠키',order_unit:'Bag'});
test('all six pieces precede all six boxes; crunchy cookie set leads the other cookies',()=>{
 for(const lang of ['ko','en']){
  const source=[other('dark'),...flavors.toReversed(),other('pantry-cookie-set'),other('pecan')];
  const rows=externalRequestProducts(source,lang);
  assert.deepEqual(rows.slice(0,6).map(p=>p.id),externalDubaiFlavors);
  assert.deepEqual(rows.slice(6,12).map(p=>p.source_product_id),externalDubaiFlavors);
  assert.deepEqual(rows.slice(12).map(p=>p.id),['pantry-cookie-set','dark','pecan']);
  assert.equal(new Set(rows.map(p=>p.id)).size,15);
  assert.ok(rows.slice(0,6).every(p=>(lang==='en'?p.name_en:p.name_ko).endsWith(lang==='en'?'Piece':'낱개')));
  assert.ok(rows.slice(6,12).every(p=>p.quantity_factor===64));
 }
});
test('pieces and boxes consolidate once into canonical pieces for requests and production',()=>{
 const rows=externalRequestProducts(flavors);
 for(const id of externalDubaiFlavors){
  const q=externalRequestTotal(rows,{[id]:'3',['external-box-'+id]:'1'},id);
  assert.equal(q,67);
  const form={recipient_key:'pat',date:'2026-12-21',items:[{product_id:id,quantity:q}]};
  const payload=requestPayload(form);
  const orders=externalProductionOrders([{id:'example',status:'ready',dispatch_date:form.date,...payload}],form.date);
  assert.deepEqual(orders[0].kream_order_items,[{product_id:id,quantity:67}]);
  assert.equal(externalRequestTotal(rows,{['external-box-'+id]:'.5'},id),32);
  assert.equal(externalRequestTotal(rows,{[id]:''},id),0);
  const piece=externalPieceProduct(flavors.find(p=>p.id===id));
  assert.equal(displayQuantity(piece,67),67);
  assert.equal(inputQuantity(piece,'7'),7);
  assert.throws(()=>externalRequestInput(rows.find(p=>p.source_product_id===id),'0.3'));
  assert.throws(()=>externalRequestTotal(rows,{[id]:100000,['external-box-'+id]:1},id));
 }
});
test('unrelated products, metadata and original catalog remain intact',()=>{
 const cake={id:'cake',category:'디저트',subgroup:'홀케이크',order_unit:'EA'};
 const tea={id:'canned-tea-assorted',category:'원재료·음료',subgroup:'캔 음료',order_unit:'EA'};
 const source=[cake,...flavors,tea],before=JSON.stringify(source);
 const rows=externalRequestProducts(source);
 assert.equal(rows.find(p=>p.id==='cake'),cake);assert.equal(rows.find(p=>p.id===tea.id),tea);
 assert.equal(JSON.stringify(source),before);
 assert.equal(externalRequestProducts([flavors[0]]).length,2);
});
test('favorites place all six pieces and all six boxes at the very bottom, including crack',()=>{
 const cake={id:'cake',category:'디저트',subgroup:'홀케이크'};
 const rows=externalRequestProducts([flavors[5],cake,other('pantry-cookie-set'),...flavors.slice(0,5)],'ko',{favorites:true});
 assert.deepEqual(rows.slice(-12,-6).map(p=>p.id),externalDubaiFlavors);
 assert.deepEqual(rows.slice(-6).map(p=>p.source_product_id),externalDubaiFlavors);
 assert.ok(rows.findIndex(p=>p.id==='cake')<rows.findIndex(p=>p.id==='chewy'));
 assert.deepEqual(externalRequestFavorites(flavors).map(p=>p.id).sort(),[...externalDubaiFlavors].sort());
});

test('tea cans follow hwachae and mango, preserving unrelated product order',()=>{
 const p=id=>({id});
 const source=['cake','canned-tea-assorted','bread','sheet-c5a9813f13','sheet-92360ca4c8','sheet-7655afbe86','cookie'].map(p);
 assert.deepEqual(externalTeaOrder(source).map(p=>p.id),['cake','bread','sheet-92360ca4c8','sheet-c5a9813f13','canned-tea-assorted','sheet-7655afbe86','cookie']);
 assert.deepEqual(externalTeaOrder([p('canned-tea-assorted'),p('cake')]).map(p=>p.id),['canned-tea-assorted','cake']);
});

test('favorite sets and added flavors stay beside their product families',()=>{
 const rows=[{id:'tiramisu-taro',subgroup:'티라미수'},{id:'sourdough-black-sesame',subgroup:'사워도우'},
 {id:'item-df298e49-8bf2-4060-b7ce-c3be0c703bdd'}, {id:'tiramisu',subgroup:'티라미수'},
 {id:'sourdough-plain',subgroup:'사워도우'},{id:'pantry-cookie-set'},
 {id:'sourdough-olive',subgroup:'사워도우'},{id:'tiramisu-matcha',subgroup:'티라미수'},
 {id:'montblanc-sourdough-set',subgroup:'사워도우'},{id:'tiramisu-earl-grey',subgroup:'티라미수'}];
 const ids=externalRelatedOrder(rows).map(p=>p.id);
 assert.deepEqual(ids.slice(ids.indexOf('sourdough-olive'),ids.indexOf('sourdough-olive')+3),['sourdough-olive','sourdough-black-sesame','montblanc-sourdough-set']);
 assert.deepEqual(ids.slice(ids.indexOf('tiramisu-matcha'),ids.indexOf('tiramisu-matcha')+3),['tiramisu-matcha','tiramisu-earl-grey','tiramisu-taro']);
 assert.equal(ids[ids.indexOf('pantry-cookie-set')+1],'item-df298e49-8bf2-4060-b7ce-c3be0c703bdd');
 assert.equal(new Set(ids).size,rows.length);
});
