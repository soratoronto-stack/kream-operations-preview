import test from 'node:test';import assert from 'node:assert/strict';
import {externalPreparationOrders,isYorkMillsDestination,verifyExternalDispatch} from '../dispatch-external.mjs';
import {buildStorageRows,splitStorageEntries,rowEntryKey} from '../dispatch-storage-model.mjs';
test('all external destinations use original IDs and snapshots, exact date and ready status only',()=>{
 const item={product_id:'cake',name_ko:'딸기 레어 치즈케이크',order_unit:'EA',quantity:3};const source={id:'external',destination:'York Mills Galleria',dispatch_date:'2026-12-15',status:'ready',items:[item],note:'Keep this note'};
 for(const value of ['York Mills Galleria','Galleria · York Mills','YorkMills (G)','욕밀스 갤러리아'])assert.ok(isYorkMillsDestination(value));
 assert.equal(isYorkMillsDestination('Galleria K-Town'),false);
 const rows=externalPreparationOrders([source,{...source,id:'old',dispatch_date:'2026-12-14'},{...source,id:'sent',status:'dispatched'},{...source,id:'cancel',status:'cancelled'},{...source,id:'other',destination:'Nations'}],'2026-12-15');
 assert.equal(rows.length,2);assert.equal(rows[0].id,source.id);assert.equal(rows[0].note,source.note);assert.equal(rows[0].source_kind,'external');assert.equal(rows[0].store_id,'galleria-yorkmills');
 const product={id:'cake',name_ko:item.name_ko,subgroup:'레어 치즈케이크',order_unit:'EA'};
 const store={id:'finch-order',store_id:'finch',delivery_date:'2026-12-15',status:'submitted',kream_order_items:[{...item,quantity:2}]};
 const result=buildStorageRows([store,...rows],[product],[],'2026-12-15');assert.equal(result.rows[0].total,8);assert.equal(result.rows[0].stores['galleria-yorkmills'],3);
 assert.deepEqual(splitStorageEntries(result.rows,'galleria-yorkmills',{[rowEntryKey(result.rows[0],'galleria-yorkmills')]:2}),{external:[{product_id:'cake',quantity:2}]});
});
test('finalization verification checks original external record and every actual quantity',async()=>{
 const payload={request_id:'original',actual_items:[{product_id:'cake',quantity:2}]};
 const db=data=>({from:()=>({select:()=>({eq:(_key,id)=>{assert.equal(id,'original');return {single:async()=>({data})};}})})});
 await verifyExternalDispatch(db({status:'dispatched',actual_items:payload.actual_items}),payload);
 await assert.rejects(verifyExternalDispatch(db({status:'ready',actual_items:payload.actual_items}),payload),/UNVERIFIED/);
 await assert.rejects(verifyExternalDispatch(db({status:'dispatched',actual_items:[{product_id:'cake',quantity:3}]}),payload),/UNVERIFIED/);
});

test('all named and custom recipients remain separate without duplicating repeated source IDs',()=>{
 const destinations=['K-town(G)','York Mills(G)','PAT(M)','Bestco',"Egg's morning",'Clinic: North','Clinic: South'];
 const requests=destinations.map((destination,i)=>({id:String(i),destination,status:'ready',dispatch_date:'2026-12-16',items:[]}));
 const orders=externalPreparationOrders([...requests,requests[0]],'2026-12-16');
 assert.equal(orders.length,7);assert.equal(new Set(orders.map(o=>o.store_id)).size,7);assert.ok(orders.every(o=>!o.store_id.includes(':')));assert.deepEqual(orders.map(o=>o.id),requests.map(o=>o.id));
});
