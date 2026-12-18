import test from 'node:test';
import assert from 'node:assert/strict';
import {dayOverview,overviewAllowed,OVERVIEW_STORES,weekStart,localParts,scheduledMinutes,scheduledTotal,durationText} from '../staff/schedule-overview-model.mjs';
import {navigationGroups} from '../staff/access.mjs';
test('named unregistered shift is visible pending signup and links without replacing shift',()=>{
 const pending={...shift('hyunju-1',null),name:'현주(T)',unregistered:true};
 const before=dayOverview(data([pending],[]));assert.equal(before[0].name,'현주(T)');assert.equal(before[0].status,'pending');assert.equal(before[0].user_id,null);
 const linked={...pending,user_id:'new-account',name:'현주',unregistered:false};
 const after=dayOverview(data([linked],[]));assert.equal(after[0].id,before[0].id);assert.equal(after[0].start_min,before[0].start_min);assert.equal(after[0].end_min,before[0].end_min);assert.equal(after[0].status,'planned');
});
const now='2026-12-18T19:20:00Z';
const shift=(id,user,date='2026-12-18',start=540,end=1020)=>({id,user_id:user,name:user,store_id:'downtown',shift_date:date,start_min:start,end_min:end});
const card=(id,user,clock_in='2026-12-18T14:00:00Z',extra={})=>({id,user_id:user,name:user,store_id:'downtown',clock_in,clock_out:null,on_break:false,...extra});
const data=(shifts,attendance)=>({today:'2026-12-18',captured_at:now,shifts,attendance});
test('unconfirmed end remains null and uses actual punches for status',()=>{
 const s={...shift('tbd','a','2026-12-18',450,null),end_pending:true};
 let out=dayOverview(data([s],[]));assert.equal(out[0].end_min,null);assert.equal(out[0].status,'planned');
 out=dayOverview(data([s],[card('a','a')]));assert.equal(out[0].status,'working');assert.equal(out[0].end_min,null);
});
test('only three stores and approved active viewers',()=>{
 assert.deepEqual(OVERVIEW_STORES,['downtown','richmond-hill','finch']);
 assert.equal(overviewAllowed({active:true,role:'factory',schedule_overview_access:true}),true);
 for(const p of [{active:false,role:'owner',schedule_overview_access:true},{active:true,role:'midland_owner',schedule_overview_access:true},{active:true,role:'factory'}])assert.equal(overviewAllowed(p),false);
 assert.equal(overviewAllowed({active:true,role:'owner',schedule_overview_access:true},true),false);
});
test('entire day includes not clocked in, working, break, completed',()=>{
 const out=dayOverview(data(['a','b','c','d'].map(u=>shift(u,u)),[card('b','b'),card('c','c',undefined,{on_break:true}),card('d','d',undefined,{clock_out:'2026-12-18T18:00:00Z'})]));
 assert.deepEqual(Object.fromEntries(out.map(r=>[r.name,r.status])),{a:'planned',b:'working',c:'break',d:'done'});
});
test('overdue clock-out never counts as active and Midland never appears',()=>{
 const out=dayOverview(data([shift('a','a'),{...shift('mid','mid'),store_id:'midland'}],[card('old','a','2026-12-17T14:00:00Z'),{...card('mid','mid'),store_id:'midland'}]));
 assert.deepEqual(out.map(r=>r.status),['planned','stale']);assert.equal(out.filter(r=>r.status==='working').length,0);
});
test('actual unscheduled work appears and overnight shift is retained',()=>{
 const out=dayOverview(data([shift('night','night','2026-12-17',1320,1560)],[card('n','night','2026-12-18T03:00:00Z'),card('u','unscheduled')]));
 assert.equal(out.find(r=>r.id==='night').status,'working');assert.equal(out.find(r=>r.name==='unscheduled').status,'working');assert.equal(out.length,2);
});
test('one timecard cannot mark both split shifts working',()=>{
 const out=dayOverview(data([shift('first','a','2026-12-18',420,780),shift('second','a','2026-12-18',900,1320)],[card('a','a','2026-12-18T12:00:00Z',{clock_out:'2026-12-18T18:00:00Z'})]));
 assert.deepEqual(out.map(r=>r.status),['done','planned']);
});
test('Toronto date/week boundary and navigation permission',()=>{
 assert.equal(localParts('2026-12-21T02:00:00Z').date,'2026-12-20');assert.equal(weekStart('2026-12-20'),'2026-12-14');
 const pages=[['schedulecheck'],['team'],['production']];
 assert.equal(navigationGroups(pages,'factory',false).flatMap(g=>g.pages).some(p=>p[0]==='schedulecheck'),false);
 assert.equal(navigationGroups(pages,'factory',true).flatMap(g=>g.pages).some(p=>p[0]==='schedulecheck'),true);
 assert.equal(navigationGroups(pages,'midland_owner',true).flatMap(g=>g.pages).some(p=>p[0]==='schedulecheck'),false);
});

test('overview is top-level beside HR and legacy scheduling stays separate',()=>{
 const pages=[['overview'],['hr'],['schedulecheck'],['team'],['production']];
 const owner=navigationGroups(pages,'owner',true);assert.deepEqual(owner.slice(0,2).flatMap(g=>g.pages.map(p=>p[0])),['overview','hr','schedulecheck']);
 assert.ok(owner.find(g=>g.key==='stores').pages.some(p=>p[0]==='team'));
 const factory=navigationGroups(pages,'factory',true).flatMap(g=>g.pages);assert.ok(factory.some(p=>p[0]==='schedulecheck'));assert.ok(!factory.some(p=>p[0]==='team'));
});

test('scheduled durations and daily labor sum include split shifts and overnight ends',()=>{
 const shifts=[shift('a','a','2026-12-18',450,840),shift('b','a','2026-12-18',900,1020),shift('night','b','2026-12-18',1380,1530)];
 assert.equal(scheduledMinutes(shifts[0]),390);
 assert.deepEqual(scheduledTotal(shifts),{minutes:660,pending:0});
 assert.equal(durationText(390),'6시간 30분');assert.equal(durationText(390,'en'),'6h 30m');
 assert.equal(durationText(660),'11시간');
});
test('unknown end cannot silently become zero or reduce a known total',()=>{
 const shifts=[shift('a','a'),{...shift('pending','b'),end_min:null,end_pending:true}];
 assert.deepEqual(scheduledTotal(shifts),{minutes:480,pending:1});
 assert.equal(scheduledMinutes({start_min:450,end_min:null}),null);
 assert.equal(scheduledMinutes({start_min:450,end_min:400}),null);
 assert.equal(durationText(null),'미정');assert.deepEqual(scheduledTotal([]),{minutes:0,pending:0});
});
