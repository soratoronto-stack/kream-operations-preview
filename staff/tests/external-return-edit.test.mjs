import {test} from 'node:test';import assert from 'node:assert/strict';
import {returnEditPayload,returnEditMatches} from '../external-returns.mjs';
const edit={date:'2026-12-17',recipient_key:'other',destination:' Cafe ',note:'immutable note',items:[{product_id:'a',quantity:'5'}]};
test('edit sends only origin and quantities; keeps dates and notes unchanged',()=>assert.deepEqual(returnEditPayload(edit),{recipient_key:'other',destination:'Cafe',items:[{product_id:'a',quantity:5}]}));
test('empty custom company and invalid quantities cannot save',()=>{assert.throws(()=>returnEditPayload({...edit,destination:' '}));for(const quantity of ['',0,-1,1.5,100001])assert.throws(()=>returnEditPayload({...edit,items:[{product_id:'a',quantity}]}));});
test('readback requires exact source, custom name and quantity set',()=>{const p=returnEditPayload(edit),saved={...p};assert.equal(returnEditMatches(saved,p),true);assert.equal(returnEditMatches({...saved,destination:'Different'},p),false);assert.equal(returnEditMatches({...saved,items:[{product_id:'a',quantity:3}]},p),false);assert.equal(returnEditMatches({...saved,items:[...saved.items,{product_id:'b',quantity:1}]},p),false);});
