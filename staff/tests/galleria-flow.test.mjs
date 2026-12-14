import test from 'node:test';import assert from 'node:assert/strict';
import {groupHistory,aggregateFactoryItems} from '../galleria-flow.mjs';
test('all historical records survive month/date grouping with latest first',()=>{
 const rows=[{dispatch_date:'2026-11-23',created_at:'a'},{dispatch_date:'2026-12-14',created_at:'a'},{dispatch_date:'2026-11-27',created_at:'a'},{dispatch_date:'2026-12-14',created_at:'b'}];const groups=groupHistory(rows);
 assert.deepEqual(groups.map(m=>m.month),['2026-12','2026-11']);assert.deepEqual(groups[1].days.map(d=>d.date),['2026-11-27','2026-11-23']);assert.equal(groups[0].days[0].records.length,2);assert.equal(groups[0].days[0].records[0].created_at,'b');assert.equal(rows.length,4);
});
test('factory quantities aggregate only identical products and units',()=>{
 const sources=[{items:[{product_id:'a',order_unit:'EA',quantity:2},{product_id:'b',order_unit:'Bag',quantity:1}]},{items:[{product_id:'a',order_unit:'EA',quantity:3},{product_id:'a',order_unit:'Bag',quantity:1}]}];const items=aggregateFactoryItems(sources);assert.equal(items.length,3);assert.equal(items[0].quantity,5);assert.equal(sources[0].items[0].quantity,2);
});
