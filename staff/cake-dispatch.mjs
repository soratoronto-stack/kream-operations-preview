import {compareCakeFlavors} from './cake-flavor-order.mjs?v=20261217-cake-flavor-order';
import {readAllRows} from './read-rows.mjs';
import {cakeLines,cakeGroups,cakePendingForStore,cakeReferences,splitCakeChecks} from './cake-preparation-model.mjs?v=20261217-cake-preparation';
import {restoreWorkflowFocus} from './workflow-shared.mjs?v=20261214-yorkmills';
const sessions=new WeakMap(),active=new Set(),drafts=new Map();
export function clearCakeDispatch(){drafts.clear();for(const s of active)s.stop();}
export const hasCakeDrafts=()=>drafts.size>0;
export async function loadCakeData(db,date){
 if(!db)return {reservations:[],shipments:[]};
 const [reservations,shipments]=await Promise.all([
  readAllRows(()=>db.from('kream_cake_reservations').select('source_order_id,order_number,status,store_id,pickup_location,pickup_date,pickup_time,customer_note,items,content_hash').eq('pickup_date',date).order('source_order_id')),
  readAllRows(()=>db.from('kream_cake_shipments').select('*').eq('pickup_date',date).order('source_order_id'))
 ]);return {reservations,shipments};
}
export function watchCakeData(host,{db,key,load,initial,onChange,onError}){
 if(!db?.channel)return null;let s=sessions.get(host);if(s&&!s.stopped&&s.key===key){s.onChange=onChange;s.onError=onError;return s;}s?.stop();
 let signature=JSON.stringify(initial),busy=false,again=false,poll;const doc=host.ownerDocument||globalThis.document;
 s={key,onChange,onError,stopped:false};sessions.set(host,s);active.add(s);
 s.refresh=async()=>{if(s.stopped||host.isConnected===false){s.stop();return;}if(busy){again=true;return;}busy=true;try{const data=await load();if(s.stopped)return;const next=JSON.stringify(data);if(next!==signature){signature=next;s.onChange(data);}}catch(e){s.onError?.(e);}finally{busy=false;if(again){again=false;void s.refresh();}}};
 const channel=db.channel('cake-prep-'+Math.random().toString(36).slice(2)).on('postgres_changes',{event:'*',schema:'public',table:'kream_cake_reservations'},()=>void s.refresh()).on('postgres_changes',{event:'*',schema:'public',table:'kream_cake_shipments'},()=>void s.refresh()).subscribe(status=>{if(status==='SUBSCRIBED')void s.refresh();});
 const visible=()=>{if(!doc?.hidden)void s.refresh();};doc?.addEventListener?.('visibilitychange',visible);globalThis.addEventListener?.('online',visible);
 poll=setInterval(()=>{if(host.isConnected===false)s.stop();else if(!doc?.hidden)void s.refresh();},10000);
 s.stop=()=>{if(s.stopped)return;s.stopped=true;active.delete(s);clearInterval(poll);doc?.removeEventListener?.('visibilitychange',visible);globalThis.removeEventListener?.('online',visible);void db.removeChannel(channel);};return s;
}
const key=(date,g,size)=>JSON.stringify([date,g.key,size]);
export function reservedCakeTable(data,c,completed=false){
 const {t,esc,date,lang}=c,groups=cakeGroups(cakeLines(data?.reservations,data?.shipments).filter(l=>!l.finalized));
 groups.sort(compareCakeFlavors);
 const shown=groups.filter(g=>g.lines.every(l=>l.checked)===completed);if(!shown.length)return '';
 const sizes=[4,6,8],extra=[...new Set(shown.flatMap(g=>g.lines.map(l=>l.size)).filter(s=>!sizes.includes(s)))];
 const row=(g,cols,offset)=>`<tr class="${offset%2?'sd-shaded':''}"><th scope="row">${esc(lang==='en'?g.flavorEn:g.flavorKo)}${g.recipe.length?`<small>${esc(g.recipe.map(o=>o.value).join(' · '))}</small>`:''}<small class="sd-flavor-total">${g.lines.reduce((n,l)=>n+(completed?l.actual:l.quantity),0)} ${t('개','pcs')}</small></th>${cols.map(size=>{const lines=g.lines.filter(l=>l.size===size),total=lines.reduce((n,l)=>n+l.quantity,0),d=drafts.get(key(date,g,size));return `<td>${total?(completed?lines.reduce((n,l)=>n+l.actual,0):`<input type="number" inputmode="numeric" min="0" max="${total}" step="1" value="${esc(d?.value??lines.reduce((n,l)=>n+l.actual,0))}" id="cake-qty-${esc(encodeURIComponent(g.key))}-${size??'unknown'}" data-cake-quantity="${esc(g.key)}" data-cake-size="${size??'unknown'}" aria-label="${esc(g.flavorEn+' '+(size??t('크기 확인','check size')))}" ${c.preview?'disabled':''}>`):'—'}</td>`;}).join('')}<td><div class="sd-actions">${completed?`<button type="button" data-cake-undo="${esc(g.key)}" ${c.preview?'disabled':''}>${t('되돌리기','Undo')}</button>`:`<button type="button" data-cake-send="${esc(g.key)}" ${c.preview?'disabled':''}>${t('출고','Send')}</button><button type="button" data-cake-none="${esc(g.key)}" ${c.preview?'disabled':''}>${t('미출고','Not sent')}</button>`}</div></td></tr>`;
 const section=(cols,items,title)=>items.length?`<article class="sd-group"><header class="sd-item-head"><strong>${title}</strong></header><table class="sd-table sd-flavor-rows sd-reserved-cakes"><colgroup><col class="sd-flavor-col">${cols.map(()=>'<col>').join('')}<col class="sd-row-action-col"></colgroup><thead><tr><th>${t('맛','Flavor')}<br>${t('총수량','Total')}</th>${cols.map(s=>`<th>${s==null?t('크기 확인','Check size'):s+'″'}</th>`).join('')}<th>${completed?t('완료','Done'):t('출고','Dispatch')}</th></tr></thead><tbody>${items.map((g,i)=>row(g,cols,i)).join('')}</tbody></table></article>`:'';
 // Nonstandard sizes remain visible, in a separate compact table instead of widening the phone table.
 return section(sizes,shown.map(g=>({...g,lines:g.lines.filter(l=>sizes.includes(l.size))})).filter(g=>g.lines.length),t('예약 케이크','Reserved cakes'))+extra.map(s=>section([s],shown.map(g=>({...g,lines:g.lines.filter(l=>l.size===s)})).filter(g=>g.lines.length),t('예약 케이크 · 특수 규격 확인','Reserved cakes · review size'))).join('');
}
export function cakeRequestsMarkup(data,c,walkins=[]){
 const {t,esc,stores=[],lang}=c,lines=cakeLines(data?.reservations,data?.shipments),ids=[...new Set([...lines.map(l=>l.reservation.store_id),...walkins.flatMap(r=>Object.keys(r.stores))])];
 if(!ids.length)return '';
 return `<section class="sd-cake-requests"><h3>${t('지점별 출고·요청사항','Dispatch & requests by location')}</h3>${ids.map(id=>`<details><summary>${esc(stores.find(s=>s.id===id)?.name||id)}</summary>${lines.filter(l=>l.reservation.store_id===id).map(l=>`<p><strong>${t('예약','Reserved')} #${esc(l.reservation.order_number)} · ${esc(l.reservation.pickup_time?.slice(0,5)||'')}</strong><br>${esc(l.name)} × ${l.quantity}${(l.reservation.items[l.index].options||[]).length?`<br>${esc(l.reservation.items[l.index].options.map(o=>o.label+': '+o.value).join(' · '))}`:''}${l.reservation.customer_note?`<br>${esc(l.reservation.customer_note)}`:''}${l.changedAfterFinalization?`<strong class="sd-error">${t('출고 후 주문변경 · 다시 확인 필요','Booking changed after loading · review required')}</strong>`:''}</p>`).join('')}${walkins.filter(r=>r.stores[id]>0).map(r=>`<p>${r.id==='reservation-cake'||/예약/.test(r.name_ko||'')?t('예약','Reserved'):t('워크인','Walk-in')} · ${esc(lang==='en'?r.name_en:r.name_ko)} × ${r.stores[id]}</p>`).join('')}</details>`).join('')}</section>`;
}
export function cakeDestination(data,store,c){const lines=cakePendingForStore(data,store),{esc,t}=c;
 return {lines,ready:lines.every(l=>l.checked),count:lines.reduce((n,l)=>n+l.actual,0),references:cakeReferences(lines),markup:lines.map(l=>`<tr><th>${t('예약','Reserved')} #${esc(l.reservation.order_number)} · ${esc(l.name)}</th><td>${l.checked?l.actual+' '+t('개','pcs'):t('미확인 · 케이크 폴더','Unchecked · Cakes tab')}</td></tr>`).join('')};
}
export function bindCakeChecks(root,c,redraw){
 const data=c.cakes||{},groups=cakeGroups(cakeLines(data.reservations,data.shipments).filter(l=>!l.finalized));
 root.querySelectorAll('[data-cake-quantity]').forEach(el=>el.oninput=()=>{const g=groups.find(g=>g.key===el.dataset.cakeQuantity),size=el.dataset.cakeSize==='unknown'?null:Number(el.dataset.cakeSize),k=key(c.date,g,size);drafts.set(k,{value:el.value,lines:drafts.get(k)?.lines||g.lines.filter(l=>l.size===size)});});
 root.querySelectorAll('[data-cake-send],[data-cake-none],[data-cake-undo]').forEach(b=>b.onclick=async()=>{
  if(c.preview||root.dataset.cakeBusy)return;const g=groups.find(g=>g.key===(b.dataset.cakeSend||b.dataset.cakeNone||b.dataset.cakeUndo));if(!g)return;
  root.dataset.cakeBusy='1';const affected=[...new Set(g.lines.map(l=>l.size))];
  try{const changes=affected.flatMap(size=>{const lines=g.lines.filter(l=>l.size===size),d=drafts.get(key(c.date,g,size)),value=b.hasAttribute('data-cake-none')?0:d?d.value:lines.reduce((n,l)=>n+l.actual,0);if(value==='')throw Error('CAKE_QUANTITY_INVALID');return splitCakeChecks(d?.lines||lines,Number(value),!b.hasAttribute('data-cake-undo'));});
   const r=await c.db.rpc('kream_check_pickup_cakes',{changes});if(r.error)throw r.error;for(const size of affected)drafts.delete(key(c.date,g,size));await redraw();
  }catch{c.say(c.t('케이크 수량이나 주문이 변경됐어요. 최신 내용을 확인하고 다시 눌러 주세요.','Cake quantities or bookings changed. Review the latest values and retry.'),true);for(const size of affected)drafts.delete(key(c.date,g,size));await redraw();}finally{delete root.dataset.cakeBusy;}
 });
}
export async function finalizeCakes(db,store,date,references){if(!references.length)return;const r=await db.rpc('kream_load_pickup_cakes',{target_store:store,target_date:date,expected:references});if(r.error)throw r.error;
 const rows=await readAllRows(()=>db.from('kream_cake_shipments').select('source_order_id,source_hash,finalized_at').eq('pickup_date',date).eq('store_id',store).order('source_order_id'));
 if(references.some(ref=>!rows.some(s=>String(s.source_order_id)===String(ref.source_order_id)&&s.source_hash===ref.source_hash&&s.finalized_at)))throw Error('CAKE_DISPATCH_NOT_VERIFIED');
}
export {cakePendingForStore,cakeLines};
export function cakeHistoryMarkup(data,c){const {esc,t,lang}=c,rows=(data?.shipments||[]).filter(s=>s.finalized_at);if(!rows.length)return '';return `<details class="panel"><summary>${t('예약 케이크 출고 확정 이력','Reserved cake dispatch history')}</summary>${rows.map(s=>`<details><summary>${esc(s.pickup_date)} · #${esc(s.finalized_items?.[0]?.order_number||s.source_order_id)} · ${esc(c.stores.find(x=>x.id===s.store_id)?.name||s.store_id)}</summary><p>${esc(s.finalized_name)} · ${esc(new Intl.DateTimeFormat(lang==='en'?'en-CA':'ko-KR',{timeZone:'America/Toronto',dateStyle:'short',timeStyle:'short'}).format(new Date(s.finalized_at)))}</p>${(s.finalized_items||[]).map(i=>`<p>${esc(i.name)} · ${i.quantity} ${t('개','pcs')}${i.quantity<i.ordered?` <small>${t('미출고','Not sent')} ${i.ordered-i.quantity}</small>`:''}</p>`).join('')}${!data.reservations.some(r=>r.source_order_id===s.source_order_id&&r.content_hash===s.source_hash&&['processing','completed'].includes(r.status))?`<p class="sd-error">${t('출고 이후 원주문이 변경되었거나 취소됐어요. 확인해 주세요.','Original booking changed or was cancelled after loading. Please review.')}</p>`:''}</details>`).join('')}</details>`;}
