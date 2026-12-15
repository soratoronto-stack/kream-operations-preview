import test from 'node:test';
import assert from 'node:assert/strict';
import {workLogForDay, workLogDays, syncWorkLog} from '../work-log.mjs';
import {zonedToISO} from '../team-logic.mjs';

const D = '2026-12-14';
const at = (min, date = D) => zonedToISO(date, min);
const people = [{id: 'a', name: '수희'}, {id: 'b', name: '하준'}, {id: 'c', name: '민지'}, {id: 'd', name: '웅섭'}];
const shifts = [
  {id: 's1', store_id: 'richmond-hill', date: D, user_id: 'a', start_min: 600, end_min: 960, published: true},
  {id: 's2', store_id: 'richmond-hill', date: D, user_id: 'b', start_min: 600, end_min: 960, published: true},
  {id: 's3', store_id: 'richmond-hill', date: D, user_id: 'c', start_min: 720, end_min: 1080, published: true},
  {id: 's4', store_id: 'richmond-hill', date: D, user_id: 'd', start_min: 540, end_min: 900, published: true}
];
const timecards = [
  {id: 't1', user_id: 'a', store_id: 'richmond-hill', clock_in: at(604), clock_out: at(963), breaks: []},            // 4분 늦음 = 봐줌
  {id: 't2', user_id: 'b', store_id: 'richmond-hill', clock_in: at(617), clock_out: null, breaks: []},              // 17분 지각 + 퇴근 안 찍음
  {id: 't4', user_id: 'd', store_id: 'richmond-hill', clock_in: at(538), clock_out: at(1001), breaks: [{start: at(700), end: at(730)}]}   // 퇴근 늦게 찍음 +101분
];
const later = new Date(at(600, '2026-12-15'));

test('exact minutes, late, missing punches and late clock-out are flagged', () => {
  const rows = workLogForDay({timecards, shifts, people, store: 'richmond-hill', date: D, now: later});
  const by = Object.fromEntries(rows.map(r => [r.name, r]));
  assert.deepEqual(by['수희'].flags, []);
  assert.equal(by['수희'].minutes, 359); assert.equal(by['수희'].in, '10:04'); assert.equal(by['수희'].out, '16:03'); assert.equal(by['수희'].sched, '10:00–16:00');
  assert.deepEqual(by['하준'].flags, ['late', 'no_out']); assert.equal(by['하준'].late, 17); assert.equal(by['하준'].minutes, null);
  assert.deepEqual(by['민지'].flags, ['no_in']); assert.equal(by['민지'].in, '');
  assert.deepEqual(by['웅섭'].flags, ['late_out']); assert.equal(by['웅섭'].late_out, 101); assert.equal(by['웅섭'].minutes, 463 - 30); assert.equal(by['웅섭'].break_min, 30);
});

test('today: shifts not started yet are not listed, open card is "working" until 30 min after the end', () => {
  const noon = new Date(at(11 * 60));
  const rows = workLogForDay({timecards, shifts, people, store: 'richmond-hill', date: D, now: noon});
  assert.equal(rows.find(r => r.name === '민지'), undefined);
  assert.deepEqual(rows.find(r => r.name === '하준').flags, ['late', 'working']);
});

test('days without records or shifts are skipped; other stores are separate', () => {
  const days = workLogDays({timecards, shifts, people}, {from: '2026-12-13', to: D, stores: ['richmond-hill', 'finch'], now: later});
  assert.deepEqual(days.map(d => d.store + '|' + d.date), ['richmond-hill|' + D]);
});

test('only changed store-days are sent again', async () => {
  const store = {}; globalThis.localStorage = {getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = v; }};
  const sent = [];
  const fetcher = async (url, o) => { sent.push(JSON.parse(o.body)); return {ok: true, json: async () => ({ok: true})}; };
  const data = {timecards, shifts, people};
  let r = await syncWorkLog(data, {from: D, to: D, stores: ['richmond-hill'], now: later, fetcher});
  assert.equal(r.sent, 1); assert.equal(sent[0].op, 'saveWorkLog'); assert.equal(sent[0].days[0].rows.length, 4);
  r = await syncWorkLog(data, {from: D, to: D, stores: ['richmond-hill'], now: later, fetcher});
  assert.equal(r.sent, 0);
  r = await syncWorkLog({...data, timecards: timecards.slice(0, 2)}, {from: D, to: D, stores: ['richmond-hill'], now: later, fetcher});
  assert.equal(r.sent, 1);
  r = await syncWorkLog(data, {from: D, to: D, stores: ['richmond-hill'], now: later, fetcher, force: true});
  assert.equal(r.sent, 1);
  delete globalThis.localStorage;
});
