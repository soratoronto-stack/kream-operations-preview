import {addDays,weekStart,localParts,zonedToISO,timeValue} from './team-logic.mjs?v=20261202-k3';
export {addDays,weekStart,localParts,timeValue};
export const OVERVIEW_STORES=['downtown','richmond-hill','finch'];
export const overviewAllowed=(profile,preview=false)=>!preview&&profile?.active===true&&profile?.role!=='midland_owner'&&profile?.schedule_overview_access===true;
const stale=(c,now)=>!c.clock_out&&(c.stale||new Date(now)-new Date(c.clock_in)>=18*3600000);
const state=(c,now)=>stale(c,now)?'stale':c.clock_out?'done':c.on_break?'break':'working';
export function dayOverview(data){
 const now=data.captured_at,day=data.today,used=new Set(),cards=(data.attendance||[]).filter(c=>OVERVIEW_STORES.includes(c.store_id));
 const rows=(data.shifts||[]).filter(s=>OVERVIEW_STORES.includes(s.store_id)&&(s.shift_date===day||s.shift_date===addDays(day,-1)&&s.end_min>1440&&new Date(zonedToISO(s.shift_date,s.end_min))>new Date(zonedToISO(day,0)))).map(s=>{
  const start=new Date(zonedToISO(s.shift_date,s.start_min)).getTime(),end=new Date(zonedToISO(s.shift_date,s.end_pending?1440:s.end_min)).getTime();
  const card=cards.filter(c=>!used.has(c.id)&&c.user_id===s.user_id&&c.store_id===s.store_id&&new Date(c.clock_in).getTime()>=start-4*3600000&&new Date(c.clock_in).getTime()<end).sort((a,b)=>Math.abs(new Date(a.clock_in)-start)-Math.abs(new Date(b.clock_in)-start))[0];
  if(card)used.add(card.id);
  return {...s,status:card?state(card,now):s.user_id?'planned':s.unregistered?'pending':'unassigned',clock_in:card?.clock_in||null,clock_out:card?.clock_out||null};
 });
 for(const c of cards){if(used.has(c.id))continue;const status=state(c,now);if(!c.clock_out||localParts(c.clock_in).date===day||localParts(c.clock_out).date===day)rows.push({...c,id:'card-'+c.id,status,shift_date:null,start_min:null,end_min:null});}
 return rows.sort((a,b)=>OVERVIEW_STORES.indexOf(a.store_id)-OVERVIEW_STORES.indexOf(b.store_id)||(a.start_min??localParts(a.clock_in).min)-(b.start_min??localParts(b.clock_in).min)||a.name.localeCompare(b.name));
}

// Published schedule duration, before any actual breaks or attendance adjustments.
export function scheduledMinutes(shift){
 if(shift.end_pending||!Number.isInteger(shift.start_min)||!Number.isInteger(shift.end_min)||shift.end_min<shift.start_min)return null;
 return shift.end_min-shift.start_min;
}
export function scheduledTotal(shifts){
 return shifts.reduce((sum,shift)=>{const minutes=scheduledMinutes(shift);if(minutes===null)sum.pending++;else sum.minutes+=minutes;return sum;},{minutes:0,pending:0});
}
export function durationText(minutes,lang='ko'){
 if(minutes===null)return lang==='ko'?'미정':'TBD';
 const hours=Math.floor(minutes/60),rest=minutes%60;
 return lang==='ko'?`${hours}시간${rest?' '+rest+'분':''}`:`${hours}h${rest?' '+rest+'m':''}`;
}
