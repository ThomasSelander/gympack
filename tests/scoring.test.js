import assert from 'node:assert/strict';
import test from 'node:test';
import { DEF, monday, score } from '../scoring.js';

process.env.TZ = 'Europe/Oslo';

const workout = (id, day, time = '12:00', sec = 1200) => ({ id, day, time, sec, km: 3 });

test('local weeks start on Monday across year and daylight saving boundaries', () => {
  assert.equal(monday('2027-01-03'), '2026-12-28');
  assert.equal(monday('2027-01-04'), '2027-01-04');
  assert.equal(monday('2027-03-28'), '2027-03-22');
  assert.equal(monday('2027-10-31'), '2027-10-25');
});

test('season and minimum duration are inclusive, ineligible runs do not use a slot', () => {
  const result = score({ ...DEF, maxDay: 1 }, [], [
    workout('before', '2026-12-27'),
    workout('short', DEF.start, '08:00', 1199),
    workout('first', DEF.start),
    workout('last', DEF.end),
    workout('after', '2027-06-21'),
  ]);
  assert.equal(result.n, 2);
  assert.equal(result.km, 6);
  assert.equal(result.sec, 2400);
  assert.match(result.why.before, /utenfor sesongen/);
  assert.match(result.why.short, /under 20 minutter/);
  assert.match(result.why.after, /utenfor sesongen/);
});

test('earliest workouts count toward daily and weekly limits, with one bonus per week', () => {
  const runs = Object.freeze([
    workout('late', '2027-01-04', '18:00'),
    workout('b', '2027-01-04', '11:00'),
    workout('a', '2027-01-04', '09:00'),
    workout('c', '2027-01-05'),
    workout('d', '2027-01-06'),
    workout('e', '2027-01-07'),
    workout('excess', '2027-01-10'),
    workout('new', '2027-01-11'),
  ]);
  const result = score(DEF, [], runs);
  assert.deepEqual(result.wk, { '2027-01-04': 5, '2027-01-11': 1 });
  assert.equal(result.n, 7);
  assert.equal(result.ses, 6);
  assert.match(result.why.late, /maks 2 per dag/);
  assert.match(result.why.excess, /maks 5 per uke/);
});

test('a free week guarantees three points without stacking with workouts', () => {
  const free = ['2027-01-04', '2027-01-11'];
  const runs = [workout('a', free[0]), workout('b', free[0])];
  assert.equal(score(DEF, free, runs).n, 6);
  assert.equal(score(DEF, free, [...runs, workout('c', '2027-01-05')]).n, 7);
});

test('monthly records reward lower 5 km times and higher repetitions only once per test', () => {
  const result = score(DEF, [], [], [
    { m: 'push', day: '2027-01-21', v: 23 },
    { m: 'push', day: '2027-01-12', v: 22 },
    { m: 'push', day: '2026-11-01', v: 20 },
    { m: 'push', day: '2027-02-01', v: 23 },
    { m: 'k5', day: '2027-01-12', v: 1500 },
    { m: 'k5', day: '2027-02-12', v: 1480 },
    { m: 'k5', day: '2027-06-21', v: 1400 },
    { m: 'sq', day: '2027-01-15', v: 25 },
  ]);
  assert.equal(result.n, 2);
  assert.deepEqual(result.rec, { push: 23, k5: 1480, sq: 25, '2027-01push': 1, '2027-02k5': 1 });
});
