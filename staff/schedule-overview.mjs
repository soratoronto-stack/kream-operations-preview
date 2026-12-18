import {OVERVIEW_STORES,overviewAllowed,dayOverview,scheduledMinutes,scheduledTotal,durationText,addDays,weekStart,localParts,timeValue} from './schedule-overview-model.mjs?v=20261218-schedule-hours';
let dispose=null;
export function disposeScheduleOverview(){dispose?.();dispose=null;}
export function renderScheduleWorkspace(host,c){
 disposeScheduleOverview();
 if(!overviewAllowed(c.profile,c.preview)){host.innerHTML='<p>'+c.t('스케줄확인 접근 권한이 없어요.','Schedule overview access is required.')+'</p>';return;}
 const esc=c.esc,t=c.t;
 host.innerHTML='<section class="schedule-overview" aria-label="'+t('3개 지점 근무 현황','Three-store staffing overview')+'"></section>';
 const board=host.querySelector('.schedule-overview');
 let tab='day',week=weekStart(localParts(new Date()).date),followCurrent=true,data=null,loading=false,failed=false,dead=false,request=0;
 const name=s=>t({'downtown':'1 다운타운','richmond-hill':'3 리치몬드힐',finch:'4 핀치'}[s],{'downtown':'1 DT','richmond-hill':'3 RICH',finch:'4 FINCH'}[s]);
 const label=s=>({working:t('근무 중','Working'),break:t('휴식 중','On break'),planned:t('출근 전','Not clocked in'),done:t('퇴근 완료','Clocked out'),stale:t('퇴근 확인 필요','Check clock-out'),pending:t('가입 대기','Awaiting signup'),unassigned:t('담당자 미정','Unassigned')})[s];
 const mark=s=>s==='working'?'● ':s==='break'?'Ⅱ ':s==='done'?'✓ ':'';
 const clock=iso=>iso?timeValue(localParts(iso).min):'';
 const range=p=>p.start_min==null?t('예정 근무 없음','No scheduled shift'):timeValue(p.start_min)+'–'+(p.end_pending?t('미정','TBD'):timeValue(p.end_min))+(p.end_min>=1440?t(' +1일',' +1d'):'');
 const duration=minutes=>t(durationText(minutes,'ko'),durationText(minutes,'en'));
 const hours=p=>`<span class="so-hours">${t('예정 ','Scheduled ')}${p.start_min==null?t('없음','none'):duration(scheduledMinutes(p))}</span>`;
 const total=shifts=>{const sum=scheduledTotal(shifts);return t('예정 합계 ','Scheduled total ')+duration(sum.minutes)+(sum.pending?t(` + 미정 ${sum.pending}건`,` + ${sum.pending} TBD`):'');};
 const md=s=>s?.slice(5).replace('-','/');
 function draw(){
  if(dead||!board.isConnected)return;
  const all=data?dayOverview(data):[],current=all.filter(p=>['working','break'].includes(p.status)),rows=all.filter(p=>p.status!=='stale'),stale=all.filter(p=>p.status==='stale');
  const statusById=new Map(all.map(p=>[p.id,p.status]));
  const days=Array.from({length:7},(_,i)=>addDays(week,i));
  board.innerHTML=`<nav class="so-tabs" aria-label="${t('근무 현황 보기','Staffing view')}"><button type="button" data-so-tab="day" aria-pressed="${tab==='day'}">${t('지금 근무 중','Working now')}</button><button type="button" data-so-tab="week" aria-pressed="${tab==='week'}">${t('주간 한눈에','Weekly overview')}</button></nav>
   <div class="so-top"><div><strong>${tab==='day'?t('오늘 근무자','Today’s staff'):t('3개 지점 주간 스케줄','Three-store weekly schedule')}</strong><small>${data?esc(data.today)+' · '+clock(data.captured_at):t('불러오는 중…','Loading…')} · ${t('토론토 시간','Toronto time')}</small></div><button type="button" data-so-refresh ${loading?'disabled':''}>↻ ${t('새로고침','Refresh')}</button></div>
   ${failed?`<p class="so-error" role="status">${t('최신 상태를 불러오지 못했어요. 아래 내용은 마지막 확인 시점의 자료예요. 새로고침해 주세요.','Could not refresh. Any data below is from the last successful check. Please refresh.')}</p>`:''}
   ${!data?`<p class="so-note" role="status">${loading?t('근무 현황을 불러오는 중이에요.','Loading staff status.'):t('근무 현황을 확인하려면 새로고침해 주세요.','Refresh to load staff status.')}</p>`:tab==='day'?`
    <p class="so-summary">${t(`근무 중 ${current.filter(p=>p.status==='working').length}명 · 휴식 ${current.filter(p=>p.status==='break').length}명`,`Working ${current.filter(p=>p.status==='working').length} · On break ${current.filter(p=>p.status==='break').length}`)}</p>
    <div class="so-grid">${OVERVIEW_STORES.map(s=>{const staff=rows.filter(p=>p.store_id===s);return `<section class="so-store"><h3><span>${name(s)} <span class="so-total">${total((data.shifts||[]).filter(p=>p.store_id===s&&p.shift_date===data.today))}</span></span><small>${t(`오늘 ${staff.filter(p=>p.user_id||p.unregistered).length}명`,`${staff.filter(p=>p.user_id||p.unregistered).length} today`)}</small></h3><div class="so-store-people">${staff.length?staff.map(p=>`<div class="so-person ${p.status}"><div><strong>${esc(p.name||t('담당자 미정','Unassigned'))} ${hours(p)}</strong><span class="so-state">${mark(p.status)}${label(p.status)}</span></div><small>${range(p)}${p.clock_in?'<br>'+t('출근 ','In ')+clock(p.clock_in):''}${p.clock_out?' · '+t('퇴근 ','Out ')+clock(p.clock_out):''}</small></div>`).join(''):`<p class="so-empty">${t('오늘 게시된 근무·출근 기록 없음','No published shifts or clock-ins today')}</p>`}</div></section>`;}).join('')}</div>
    <p class="so-note">${t('시간·합계는 게시된 스케줄 기준(휴게 차감 전) · 미정은 합계에서 제외 · 상태는 실제 출퇴근 기준 · 30초마다 갱신','Hours and totals use published schedules before breaks · TBD excluded from totals · status uses actual punches · refreshes every 30 seconds')}</p>
    ${stale.length?`<details class="so-check"><summary>${t('퇴근 확인 필요','Check clock-out')} · ${stale.length}</summary>${stale.map(p=>`<div>${esc(name(p.store_id))} · ${esc(p.name)} · ${esc(localParts(p.clock_in).date)} ${clock(p.clock_in)}</div>`).join('')}<p>${t('18시간 이상 열린 기록 · 현재 근무 인원에서 제외','Open for 18+ hours · excluded from current staff count')}</p></details>`:''}`:`
    <div class="so-week"><button type="button" data-so-week="-1" aria-label="${t('이전 주','Previous week')}">‹</button><div><strong>${md(week)} – ${md(addDays(week,6))}</strong><small>${t('월요일–일요일 · 게시된 스케줄','Monday–Sunday · published shifts')}</small></div><button type="button" data-so-week="1" aria-label="${t('다음 주','Next week')}">›</button><button type="button" data-so-current>${t('이번 주','This week')}</button></div>
    <table class="so-week-table" aria-label="${t('3개 지점 주간 스케줄','Three-store weekly schedule')}"><colgroup><col class="so-date"><col><col><col></colgroup><thead><tr><th scope="col">${t('날짜','Day')}</th>${OVERVIEW_STORES.map(s=>`<th scope="col">${name(s)}</th>`).join('')}</tr></thead><tbody>${days.map((d,i)=>`<tr class="${d===data.today?'so-today':''}"><th scope="row">${t(['월','화','수','목','금','토','일'][i],['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][i])}<small>${Number(d.slice(-2))}${d===data.today?'<br>'+t('오늘','Today'):''}</small></th>${OVERVIEW_STORES.map(s=>{const shifts=data.shifts.filter(p=>p.shift_date===d&&p.store_id===s).sort((a,b)=>a.start_min-b.start_min||a.name.localeCompare(b.name));return `<td><div class="so-day-total">${name(s)} <span>${total(shifts)}</span></div>${shifts.length?shifts.map(p=>{const status=d===data.today?(statusById.get(p.id)||''):'';return `<div class="so-shift ${status}"><b>${mark(status)}${esc(p.name||t('담당자 미정','Unassigned'))} ${hours(p)}</b><small>${range(p)}${p.unregistered?' · '+t('가입 대기','Awaiting signup'):''}</small></div>`;}).join(''):'<span aria-label="'+t('게시된 근무 없음','No published shifts')+'">—</span>'}</td>`;}).join('')}</tr>`).join('')}</tbody></table>
    ${!data.shifts.some(p=>p.shift_date>=week&&p.shift_date<=addDays(week,6))?`<p class="so-note">${t('이 주에는 게시된 스케줄이 없어요. 기존 스케줄 관리에서 게시하면 표시돼요.','No published schedule this week. Publish it in the existing schedule editor to display it here.')}</p>`:''}
    <div class="so-legend"><span>● ${t('근무 중','Working')}</span><span>Ⅱ ${t('휴식 중','On break')}</span><span>✓ ${t('퇴근 완료','Clocked out')}</span></div><p class="so-note">${t('시간·일별 합계는 게시된 스케줄 기준(휴게 차감 전) · 미정은 합계에서 제외 · 오늘의 상태는 실제 출퇴근 기준','Hours and daily totals use published schedules before breaks · TBD excluded from totals · today’s status uses actual punches')}</p>`}`;
  board.querySelectorAll('[data-so-tab]').forEach(b=>b.onclick=()=>{tab=b.dataset.soTab;draw();});
  board.querySelector('[data-so-refresh]').onclick=()=>load();
  board.querySelectorAll('[data-so-week]').forEach(b=>b.onclick=()=>{followCurrent=false;week=addDays(week,7*Number(b.dataset.soWeek));load();});
  const currentButton=board.querySelector('[data-so-current]');if(currentButton)currentButton.onclick=()=>{followCurrent=true;week=weekStart(localParts(new Date()).date);load();};
 }
 async function load(){
  if(dead||!board.isConnected)return;
  const seq=++request,requestedWeek=week;loading=true;draw();
  try{const r=await c.db.rpc('kream_schedule_overview_with_pending',{p_week:requestedWeek});if(dead||seq!==request)return;if(r.error)throw r.error;if(!r.data||!Array.isArray(r.data.shifts)||!Array.isArray(r.data.attendance))throw Error('Invalid staffing data');data=r.data;failed=false;}
  catch(e){if(!dead&&seq===request){failed=true;if(e?.code==='42501'){data=null;c.profile.schedule_overview_access=false;}}}
  finally{if(!dead&&seq===request){loading=false;draw();}}
 }
 const tick=()=>{if(dead||!board.isConnected){disposeScheduleOverview();return;}if(document.hidden||loading)return;if(followCurrent)week=weekStart(localParts(new Date()).date);load();};
 const timer=setInterval(tick,30000),onVisible=()=>{if(!document.hidden)tick();};document.addEventListener('visibilitychange',onVisible);
 dispose=()=>{dead=true;request++;clearInterval(timer);document.removeEventListener('visibilitychange',onVisible);};
 load();
}
