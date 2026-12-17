import test from 'node:test';
import assert from 'node:assert/strict';
import {cakeItem,cakeLines,cakeGroups,cakeCount,cakeDispatchDate,splitCakeChecks,cakeReferences} from '../cake-preparation-model.mjs';
import {buildStorageRows,storageGroups} from '../dispatch-storage-model.mjs';
import {reservedCakeTable,cakeDestination} from '../cake-dispatch.mjs';
const r=(id,name,size,quantity=1,extra={})=>({source_order_id:id,order_number:String(id),status:'processing',store_id:'finch',pickup_date:'2026-12-17',content_hash:'hash-'+id,items:[{name,quantity,options:[{label:'Size',value:size}]}],...extra});
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
test('actual website formats normalize inches and flavor, preserving seasonal cake recipes',()=>{
 for(const [name,value,size,flavor] of [['Strawberry Milk - 6\\"','6\\"',6,'Strawberry Milk'],['Honey Milk - 6-in','6-in',6,'Honey Milk'],['White Christmas - Medium (6inch)','Medium (6inch)',6,'White Christmas'],['Merry Pup – Snow - 4-in','4-in',4,'Merry Pup – Snow'],['Matcha Strawberry - 4"','4"',4,'Matcha Strawberry']]){const i=cakeItem({name,quantity:1,options:[{label:'Size',value}]});assert.equal(i.size,size);assert.equal(i.flavor,flavor);}
 assert.notEqual(cakeItem({name:'Matcha Christmas - 4-in'}).key,cakeItem({name:'Matcha Strawberry - 4-in'}).key);
 assert.equal(cakeItem({name:'Cookie Gift Set',options:[{label:'Message',value:'6 inch cake please'}]}),null);
});
test('17th pickup dispatches on the 17th; zero/cancelled/unpaid gift orders are not cakes',()=>{
 const rows=[r(1,'Strawberry Milk - 4-in','4-in',2),r(2,'Strawberry Milk - 6-in','6-in',3),r(3,'Cookie Gift Set','',1),r(4,'Cake','',1,{status:'cancelled'}),r(5,'Cake','',1,{status:'pending'}),r(6,'Cake','',0)];
 assert.equal(cakeDispatchDate(rows[0]),'2026-12-17');assert.equal(cakeCount(rows),5);assert.equal(cakeGroups(cakeLines(rows)).length,1);assert.deepEqual(cakeGroups(cakeLines(rows))[0].sizes,{4:2,6:3});
});
test('requests/messages stay on the original order; recipe variants do not merge',()=>{
 const a=r(1,'Cake - 4-in','4-in'),b=r(2,'Cake - 4-in','4-in');a.items[0].options.push({label:'Message',value:'Happy birthday'});b.items[0].options.push({label:'Message',value:'For mother'});assert.equal(cakeGroups(cakeLines([a,b])).length,1);
 b.items[0].options.push({label:'Filling',value:'Chocolate'});assert.equal(cakeGroups(cakeLines([a,b])).length,2);
});
test('stale booking hashes invalidate checks and finalization changes are flagged',()=>{
 const booking=r(1,'Cake - 4-in','4-in',2),shipment={source_order_id:1,source_hash:'hash-1',revision:4,checks:{0:{quantity:0,checked:true}}};assert.equal(cakeLines([booking],[shipment])[0].actual,0);assert.equal(cakeLines([booking],[shipment])[0].checked,true);
 assert.equal(cakeLines([{...booking,content_hash:'changed'}],[shipment])[0].checked,false);assert.equal(cakeLines([{...booking,content_hash:'changed'}],[{...shipment,finalized_at:'now'}])[0].changedAfterFinalization,true);
});
test('partial/zero checks split across original bookings with revision and source hash',()=>{
 const lines=cakeLines([r(1,'Cake - 4-in','4-in',2),r(2,'Cake - 4-in','4-in',2)]);const checks=splitCakeChecks(lines,3);assert.deepEqual(checks.map(x=>x.quantity),[2,1]);assert.equal(checks[0].revision,0);assert.equal(checks[0].source_hash,'hash-1');assert.deepEqual(splitCakeChecks(lines,0).map(x=>x.quantity),[0,0]);assert.throws(()=>splitCakeChecks(lines,5));assert.throws(()=>splitCakeChecks(lines,1.5));assert.equal(cakeReferences(lines).length,2);
});
test('special and unknown sizes remain visible without widening the three-size table',()=>{
 const data={reservations:[r(1,'Cake - 4-in','4-in',2),r(2,'Cake - 10-in','10-in'),r(3,'Custom Cake','custom')],shipments:[]};
 for(const lang of ['ko','en']){const c={t:(ko,en)=>lang==='ko'?ko:en,esc,lang,date:'2026-12-17',preview:true},html=reservedCakeTable(data,c);assert.equal((html.match(/<table/g)||[]).length,3);assert.match(html,/4″/);assert.match(html,/6″/);assert.match(html,/8″/);assert.match(html,/10″/);assert.match(html,lang==='ko'?/크기 확인/:/Check size/);assert.match(html,/data-cake-send=/);assert.match(html,/data-cake-none=/);assert.equal(cakeDestination(data,'finch',c).ready,false);}
});
test('walk-in 4-inch cakes from store orders and external requests share the original flavor matrix on their delivery day',()=>{
 const catalog=[{id:'s',name_ko:'딸기 4인치 홀케이크 (워크인)',name_en:'Strawberry 4-inch Whole Cake (Walk-in)',category:'디저트',subgroup:'홀케이크',order_unit:'EA'},{id:'m',name_ko:'망고 4인치 홀케이크 (워크인)',name_en:'Mango 4-inch Whole Cake (Walk-in)',category:'디저트',subgroup:'홀케이크',order_unit:'EA'}];
 const orders=[{id:'one',store_id:'finch',delivery_date:'2026-12-17',status:'submitted',kream_order_items:[{product_id:'s',quantity:2,order_unit:'EA'}]},{id:'two',source_kind:'external',store_id:'galleria-yorkmills',delivery_date:'2026-12-17',status:'submitted',kream_order_items:[{product_id:'m',quantity:3,order_unit:'EA'}]},{id:'tomorrow',store_id:'finch',delivery_date:'2026-12-18',status:'submitted',kream_order_items:[{product_id:'s',quantity:50,order_unit:'EA'}]}];
 const {rows}=buildStorageRows(orders,catalog,[],'2026-12-17'),groups=storageGroups(rows);assert.equal(groups.length,1);assert.equal(groups[0].zone,'cakes');assert.equal(groups[0].family.key,'walkin-cakes');assert.deepEqual(groups[0].rows.map(i=>i.total),[2,3]);assert.equal(groups[0].rows[0].family.flavorKo,'딸기');
});

test('walk-in EA and 개 are both individual cakes in one flavor table; trays remain separate',()=>{const family={key:'walkin-cakes',ko:'워크인 케이크',en:'Walk-in cakes'},rows=[{key:'a',zone:'cakes',family,order_unit:'EA'},{key:'b',zone:'cakes',family,order_unit:'개'}];assert.equal(storageGroups(rows).length,1);assert.equal(storageGroups([...rows,{...rows[0],key:'tray',order_unit:'Tray'}]).length,2);assert.deepEqual(rows.map(r=>r.order_unit),['EA','개']);});
