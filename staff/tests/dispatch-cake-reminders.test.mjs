import test from 'node:test';import assert from 'node:assert/strict';
import {cakeReminderDestinations,dispatchCakeReminders} from '../dispatch-cake-reminders.mjs';
const esc=s=>String(s).replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;'),stores=['downtown','midland','richmond-hill','finch'].map(id=>({id}));
test('reserved and walk-in cake entries always appear for all four stores even without orders',()=>{
 const html=dispatchCakeReminders({stores,t:(ko)=>ko,esc});
 assert.equal((html.match(/data-cake-kind="reservation"/g)||[]).length,4);assert.equal((html.match(/data-cake-kind="walkin"/g)||[]).length,4);
 for(const label of ['1 DT','2 MID','3 RICH','4 FINCH'])assert.ok(html.includes(label));
 assert.ok(html.includes('워크인 판매용'));assert.ok(!html.includes('disabled'));
});
test('preview and unassigned stores cannot add allocations; Wellesley maps to Downtown',()=>{
 assert.equal(cakeReminderDestinations([{id:'wellesley'}])[0].id,'wellesley');
 const html=dispatchCakeReminders({stores:[],t:(ko,en)=>en,esc});assert.equal((html.match(/disabled/g)||[]).length,8);assert.ok(!/[가-힣]/.test(html));
 const preview=dispatchCakeReminders({stores,t:(ko,en)=>en,esc,disabled:true});assert.equal((preview.match(/disabled/g)||[]).length,8);
});
