import {allowedGalleriaLocations,galleriaLocationLabel} from './galleria-locations.mjs?v=20261214-galleria-locations';
import {todayToronto} from './waste.mjs?v=20261102-whole-quantity';
let generation=0;
export function groupHistory(rows){
 const months=new Map();
 for(const row of [...rows].sort((a,b)=>b.dispatch_date.localeCompare(a.dispatch_date)||String(b.created_at).localeCompare(String(a.created_at)))){
  const month=row.dispatch_date.slice(0,7);if(!months.has(month))months.set(month,new Map());
  const days=months.get(month);if(!days.has(row.dispatch_date))days.set(row.dispatch_date,[]);days.get(row.dispatch_date).push(row);
 }
 return [...months].map(([month,days])=>({month,days:[...days].map(([date,records])=>({date,records}))}));
}
export function aggregateFactoryItems(sources){
 const items=new Map();for(const source of sources)for(const item of source.items||[]){const key=JSON.stringify([item.product_id,item.order_unit]);if(!items.has(key))items.set(key,{...item,quantity:0});items.get(key).quantity+=Number(item.quantity);}
 return [...items.values()];
}
async function allHistory(db,table,store){
 const out=[];for(let start=0;;start+=500){const r=await db.from(table).select('*').eq('store_id',store).order('dispatch_date',{ascending:false}).order('created_at',{ascending:false}).order(table==='kream_galleria_shipments'?'id':'source_id').range(start,start+499);if(r.error)throw r.error;out.push(...r.data);if(r.data.length<500)return out;}
}
export async function renderGalleriaFlow(host,c,initialLocation,onLocation){
 const token=++generation,{db,t,esc}=c,locations=allowedGalleriaLocations(c.profile);let location=initialLocation,date=todayToronto(),queue=[],history=[],busy=false,loading=false,error='',pending=null,loadSeq=0;
 const alive=()=>token===generation&&host.isConnected;
 const title=i=>c.lang==='en'?i.name_en||i.name_ko:i.name_ko||i.name_en;
 const stamp=d=>new Date(d).toLocaleString(c.lang==='en'?'en-CA':'ko-KR',{timeZone:'America/Toronto'});
 const buttons=()=>`<div class="galleria-location-buttons">${locations.map(s=>`<button data-gal-location="${s.id}" aria-pressed="${s.id===location}" ${busy||pending?'disabled':''}>${s.label}</button>`).join('')}</div>`;
 function draw(){
  if(!alive())return;const opened=new Set([...host.querySelectorAll('details[open][data-fold]')].map(e=>e.dataset.fold));
  const sources=queue.filter(s=>s.dispatch_date===date),items=aggregateFactoryItems(sources);
  const record=r=>`<section class="galleria-history-record"><p class="muted">${esc(r.recorded_name||'')} · ${esc(stamp(r.created_at))}</p><ul class="galleria-record-items">${r.items.map(i=>`<li><span>${esc(title(i))}</span><strong>${esc(i.quantity)} ${esc(i.order_unit||i.unit||'EA')}</strong></li>`).join('')}</ul>${r.note?`<p class="galleria-note">${esc(r.note)}</p>`:''}</section>`;
  host.innerHTML=`<div class="galleria-flow">${c.section==='history'?`<div class="galleria-history-locations">${buttons()}</div>`:`<div class="galleria-dispatch-toolbar"><label>${t('출고 날짜','Dispatch date')}<input data-gal-date type="date" value="${date}" ${busy||pending?'disabled':''}></label><div class="galleria-destination"><span>${t('받는 지점','Destination')}</span>${buttons()}</div></div>`}<button data-reload ${busy||pending||loading?'disabled':''}>${t('새로고침','Refresh')}</button>${error?`<p role="alert" class="error">${esc(error)}</p>`:''}${loading?`<p>${t('불러오는 중…','Loading…')}</p>`:''}${c.section==='history'?`<p class="muted">${t('월과 날짜를 누르면 실제 출고수량과 담당자·시간을 볼 수 있어요.','Open a month and date to see shipped quantities, person and time.')}</p>${groupHistory(history).map(m=>`<details class="panel galleria-month" data-fold="${m.month}"><summary>${esc(c.lang==='en'?m.month:m.month.slice(0,4)+'년 '+Number(m.month.slice(5))+'월')} <small>· ${m.days.length}${t('일',' days')}</small></summary>${m.days.map(d=>`<details class="galleria-day" data-fold="${d.date}"><summary>${esc(d.date)} · ${esc(galleriaLocationLabel(location))}</summary>${d.records.map(record).join('')}</details>`).join('')}</details>`).join('')||(!loading&&!error?`<p class="empty">${t('아직 출고 기록이 없어요.','No dispatch records yet.')}</p>`:'')}`:`<p class="muted">${t('공장에서 출고처리한 수량이 모여요. 물건을 확인한 뒤 출고 확정을 눌러 주세요.','Factory-dispatched quantities appear here. Check the goods, then confirm dispatch.')}</p><div class="galleria-pending-dates">${[...new Set(queue.map(s=>s.dispatch_date))].sort().map(d=>`<button data-date="${d}" aria-pressed="${d===date}" ${busy||pending?'disabled':''}>${esc(d)}</button>`).join('')}</div><section class="panel"><h3>${esc(galleriaLocationLabel(location))} · ${esc(date)}</h3>${items.length?`<ul class="galleria-record-items">${items.map(i=>`<li><span>${esc(title(i))}</span><strong>${esc(i.quantity)} ${esc(i.order_unit||'EA')}</strong></li>`).join('')}</ul><div class="galleria-source-notes">${sources.map(s=>`<p>${esc(s.prepared_name||'')} · ${esc(stamp(s.prepared_at))}${s.note?`<br><span class="galleria-note">${esc(s.note)}</span>`:''}</p>`).join('')}</div>`:`<p class="empty">${t('이 날짜에 공장 출고처리가 완료된 내역이 없어요.','No completed factory dispatches for this date.')}</p>`}<button data-gal-confirm class="primary" ${c.preview||busy||loading||!items.length?'disabled':''}>${busy?t('확인 중…','Confirming…'):pending?t('같은 출고 재확인','Retry same dispatch'):t('출고 확정','Confirm dispatch')}</button></section>`}</div>`;
  host.querySelectorAll('details[data-fold]').forEach(e=>e.open=opened.has(e.dataset.fold));
  host.querySelectorAll('[data-gal-location]').forEach(b=>b.onclick=()=>{if(busy||pending)return;location=b.dataset.galLocation;onLocation(location);queue=[];history=[];void load();});
  const dt=host.querySelector('[data-gal-date]');if(dt)dt.onchange=()=>{if(dt.value){date=dt.value;draw();}};
  host.querySelectorAll('[data-date]').forEach(b=>b.onclick=()=>{date=b.dataset.date;draw();});
  host.querySelector('[data-reload]').onclick=()=>load();
  const confirm=host.querySelector('[data-gal-confirm]');if(confirm)confirm.onclick=async()=>{
   if(busy||c.preview||!items.length)return;
   if(!pending)pending={request_id:crypto.randomUUID(),target_store:location,source_tokens:sources.map(s=>({source_kind:s.source_kind,source_id:s.source_id,source_version:s.source_version}))};
   busy=true;error='';draw();try{
    const r=await db.rpc('kream_confirm_galleria_factory',pending);if(r.error)throw r.error;
    const saved=await db.from('kream_galleria_factory_confirmations').select('source_id,source_kind,source_version,store_id').eq('batch_id',pending.request_id);
    if(saved.error||saved.data.length!==pending.source_tokens.length||pending.source_tokens.some(s=>!saved.data.some(x=>x.store_id===location&&x.source_kind===s.source_kind&&x.source_id===s.source_id&&x.source_version===s.source_version)))throw Error('UNVERIFIED');
    pending=null;c.say(t('출고 확정이 완료되었어요.','Dispatch confirmed.'));if(c.onNavigate){c.onNavigate('history');return;}c.section='history';await load();
   }catch(e){if(/SOURCE_CHANGED|duplicate key|MIXED_DATES/.test(e.message||'')){pending=null;busy=false;await load();error=t('다른 직원이 처리했거나 수량이 바뀌었어요. 최신 목록을 확인해 주세요.','Another person processed this or quantities changed. Review the refreshed list.');}else error=t('저장 확인이 필요해요. 같은 출고 재확인을 눌러 주세요. 중복 기록되지 않아요.','Save needs verification. Retry the same dispatch; it will not be duplicated.');}finally{busy=false;draw();}
  };
 }
 async function load(silent=false){
  if(busy||pending)return;const seq=++loadSeq,store=location;if(!silent){loading=true;error='';draw();}
  try{if(c.section==='history'){const rows=await Promise.all([allHistory(db,'kream_galleria_shipments',store),allHistory(db,'kream_galleria_factory_confirmations',store)]);if(alive()&&seq===loadSeq)history=rows.flat();}else{const r=await db.rpc('kream_galleria_factory_queue',{target_store:store});if(r.error)throw r.error;if(alive()&&seq===loadSeq)queue=r.data||[];}}
  catch{if(alive()&&seq===loadSeq)error=t('자료를 불러오지 못했어요. 새로고침해 주세요.','Could not load records. Please refresh.');}
  finally{if(alive()&&seq===loadSeq){loading=false;draw();}}
 }
 await load();const timer=setInterval(()=>{if(!alive()){clearInterval(timer);return;}if(!busy&&!pending)void load(true);},30000);timer.unref?.();
}
