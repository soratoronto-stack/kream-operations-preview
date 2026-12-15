// ⏱ 근무 기록 → Cash Count 시트: 📅 스케줄의 출퇴근 기록을 매장·날짜별로 정리해서
// 그날 캐시 카운트 박스 밑에 적어요 (분 단위 일한 시간, 지각·출퇴근 안 찍음 표시).
// 직원은 자기 기록만 볼 수 있어서, 매장 전체를 볼 수 있는 매니저 화면에서만 보내요.
// 바뀐 매장·날짜만 보내요 (이 기기에 보낸 내용의 지문을 남겨요).
import {TEAM_STORES, localParts, tcDate, breakMinutes, timeValue, addDays, today, LATE_GRACE_MIN} from './team-logic.mjs?v=20261202-k3';
import {SHEET_URL, SYNC_KEY} from './cash-count.mjs?v=20261215-worklog';

export const NO_SHOW_AFTER_MIN = 15;      // 예정 시작 15분이 지나도 출근 기록이 없으면 '출근 기록 없음'
export const OPEN_AFTER_END_MIN = 30;     // 예정 끝 30분이 지나도 퇴근을 안 찍었으면 '퇴근 안 찍음'
export const LATE_OUT_MIN = 30;           // 예정 끝보다 30분 넘게 늦게 퇴근을 찍으면 '퇴근 늦게 찍음'
const hhmm = min => timeValue(((min % 1440) + 1440) % 1440);

/** 한 매장·하루 근무 기록 → [{name, position, sched, in, out, break_min, minutes, late, late_out, flags}] */
export function workLogForDay({timecards = [], shifts = [], people = [], store, date, now = new Date()}) {
  const name = id => people.find(p => p.id === id)?.name || '—';
  const n = localParts(now), isPast = date < n.date;
  const dayShifts = shifts.filter(s => s.store_id === store && s.date === date && s.user_id && s.published !== false);
  const cards = timecards.filter(tc => tc.store_id === store && tc.clock_in && tcDate(tc) === date)
    .sort((a, b) => a.clock_in < b.clock_in ? -1 : 1);
  const used = new Set(), rows = [];
  for (const tc of cards) {
    const inMin = localParts(tc.clock_in).min;
    const sched = dayShifts.filter(s => s.user_id === tc.user_id && !used.has(s.id))
      .sort((a, b) => Math.abs(a.start_min - inMin) - Math.abs(b.start_min - inMin))[0];
    if (sched) used.add(sched.id);
    const flags = [], br = Math.round(breakMinutes(tc));
    let outMin = null, minutes = null, late = 0, lateOut = 0;
    if (tc.clock_out) {
      const o = localParts(tc.clock_out);
      outMin = o.min + (o.date > date ? 1440 : 0);
      minutes = Math.max(0, Math.round((new Date(tc.clock_out) - new Date(tc.clock_in)) / 60000) - br);
    }
    if (sched && inMin > sched.start_min + LATE_GRACE_MIN) { late = inMin - sched.start_min; flags.push('late'); }
    if (!tc.clock_out) {
      const endBy = sched ? sched.end_min + OPEN_AFTER_END_MIN : inMin + 12 * 60;
      flags.push(isPast || n.min > endBy ? 'no_out' : 'working');
    } else if (sched && outMin > sched.end_min + LATE_OUT_MIN) { lateOut = outMin - sched.end_min; flags.push('late_out'); }
    rows.push({name: name(tc.user_id), position: sched?.position || '', sched: sched ? `${hhmm(sched.start_min)}–${hhmm(sched.end_min)}` : '',
      in: hhmm(inMin), out: outMin == null ? '' : hhmm(outMin), break_min: br || 0, minutes, late, late_out: lateOut, flags});
  }
  for (const s of dayShifts) {
    if (used.has(s.id)) continue;
    const started = isPast || (date === n.date && n.min > s.start_min + NO_SHOW_AFTER_MIN);
    if (!started) continue;   // 아직 시작 전인 근무는 안 적어요
    rows.push({name: name(s.user_id), position: s.position || '', sched: `${hhmm(s.start_min)}–${hhmm(s.end_min)}`,
      in: '', out: '', break_min: 0, minutes: null, late: 0, late_out: 0, flags: ['no_in']});
  }
  return rows.sort((a, b) => (a.in || a.sched).localeCompare(b.in || b.sched) || a.name.localeCompare(b.name));
}

/** 기간의 매장·날짜별 표 (기록도 예정도 없는 날은 빼요) */
export function workLogDays(data, {from, to, stores = TEAM_STORES, now = new Date()}) {
  const out = [];
  for (let d = from; d <= to; d = addDays(d, 1)) for (const store of stores) {
    const rows = workLogForDay({...data, store, date: d, now});
    if (rows.length) out.push({store, date: d, rows});
  }
  return out;
}

const SENT_KEY = 'kream-worklog-sent-v1';
const fingerprint = day => JSON.stringify(day.rows);
function sentMap() { try { return JSON.parse(localStorage.getItem(SENT_KEY) || '{}') || {}; } catch { return {}; } }

/** 바뀐 매장·날짜만 시트에 보내요. force면 기간 전체를 다시 보내요. → {sent, skipped} */
export async function syncWorkLog(data, {from, to, stores = TEAM_STORES, staff = '', force = false, now = new Date(), fetcher = globalThis.fetch} = {}) {
  const end = [to || today(), localParts(now).date].sort()[0];
  const start = from || addDays(end, -6);
  const days = workLogDays(data, {from: start, to: end, stores, now});
  const sent = sentMap(), todo = days.filter(d => force || sent[`${d.store}|${d.date}`] !== fingerprint(d));
  if (!todo.length) return {sent: 0, skipped: days.length};
  for (let i = 0; i < todo.length; i += 20) {
    const part = todo.slice(i, i + 20);
    const r = await fetcher(SHEET_URL, {method: 'POST', headers: {'Content-Type': 'text/plain;charset=utf-8'},
      body: JSON.stringify({key: SYNC_KEY, action: 'recordCash', op: 'saveWorkLog', staff, days: part})});
    const res = await r.json().catch(() => ({}));
    if (!r.ok || res.ok === false) throw Error(res.error || 'SHEET_FAILED');
    for (const d of part) sent[`${d.store}|${d.date}`] = fingerprint(d);
    try { localStorage.setItem(SENT_KEY, JSON.stringify(sent)); } catch {}
  }
  return {sent: todo.length, skipped: days.length - todo.length};
}
