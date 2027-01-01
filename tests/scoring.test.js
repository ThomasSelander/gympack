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
  assert.deepEqual(result.weeklyBonus, { '2027-01-04': 'c' });
  assert.match(result.why.late, /maks 2 per dag/);
  assert.match(result.why.excess, /maks 5 per uke/);
});

test('a free week guarantees three points without stacking with workouts', () => {
  const free = ['2027-01-04', '2027-01-11'];
  const runs = [workout('a', free[0]), workout('b', free[0])];
  assert.equal(score(DEF, free, runs).n, 6);
  assert.deepEqual(score({ ...DEF, need: 1 }, free, runs).weeklyBonus, {});
  const extra = [...runs, workout('c', '2027-01-05'), workout('d', '2027-01-06')];
  assert.deepEqual(score({ ...DEF, need: 1 }, free, extra).weeklyBonus, { '2027-01-04': 'c' });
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

test('Avspilling teller friuker én gang og viser rekorden på første forbedring', () => {
  const free = ['2027-01-04','2027-01-11'];
  const workouts = [workout('a',free[0]),workout('b',free[0]),workout('c','2027-01-05')];
  const tests = [{day:'2026-12-30',m:'push',v:10},{day:'2027-01-07',m:'push',v:14},{day:'2027-01-05',m:'push',v:11}];
  const {daily, ...result} = score(DEF, free, workouts, tests, true);
  assert.deepEqual(daily, {'2027-01-04':3,'2027-01-05':2,'2027-01-11':3});
  assert.deepEqual(result, score(DEF, free, workouts, tests));
});

test('Sidekonkurranser skiller synlige skritt, lagpoeng, distanse, stigning og uker', async () => {
  const { DEF, sideValue } = await import('../scoring.js');
  const workouts = ['2027-01-01','2027-01-04','2027-01-05','2027-01-06','2027-01-07','2027-02-11']
    .map((day,i)=>({day, id:String(i), sec: i===4?300:1800, km:2, elev:80, time:'10:00'}));
  const value = (kind,health=[])=>sideValue({kind,start:'2027-01-04',end:'2027-02-28'},DEF,workouts,health,'2027-01-08');
  assert.equal(value('steps'),null);
  assert.equal(value('steps',[{day:'2027-01-05',steps:0}]),0);
  assert.equal(value('steps',[{day:'2027-01-07',steps:324}]),324);
  assert.equal(value('team'),3);
  const original={kind:'team',minMin:45,start:'2027-01-04',end:'2027-02-28'};
  assert.equal(sideValue(original,DEF,workouts,[],'2027-01-08'),0);
  assert.equal(value('stable'),1);
  assert.equal(value('km'),8);
  assert.equal(value('earth'),8);
  assert.equal(value('climb'),320);
});

test('friuker beholdes i historikken og begrenses til to per sesong',()=>{
  const days=['2026-01-05','2027-01-04','2027-01-04','2027-01-11','2027-01-18'];
  assert.deepEqual(score(DEF,days).free,['2027-01-04','2027-01-11']);
  assert.equal(score(DEF,days).n,6);
  assert.equal(score({...DEF,start:'2026-01-01',end:'2026-06-30'},days).n,3);
});
