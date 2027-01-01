import test from 'node:test';
import assert from 'node:assert/strict';
import { DEF } from '../scoring.js';
import { rocketLevel, seasonRace, overtakes, highlights } from '../rivals.js';

test('Raketten følger tilgjengelig nivå og beholder eget valg når det er låst opp', () => {
  assert.equal(rocketLevel({},24,125),0);
  assert.equal(rocketLevel({},25,125),1);
  assert.equal(rocketLevel({rocketLevel:3},50,125),2);
  assert.equal(rocketLevel({rocketLevel:1},100,125),1);
  assert.equal(rocketLevel({rocketLevel:-1},94,125),3);
  assert.equal(rocketLevel({rocketLevel:'2'},94,125),3);
});

test('Forbikjøring krever en tidligere ledelse. Lik poengsum endrer ikke ledelsen', () => {
  const frames = [[0,0,0],[0,1,0],[1,1,0],[2,1,0],[2,2,0],[2,3,1]].map(points => ({ points }));
  assert.equal(overtakes(frames,0),1);
  assert.equal(overtakes(frames,1),1);
  assert.equal(overtakes(frames,2),0);
});

test('Kappløp og oppsummering bruker tellende økter, sesongens friuker og delte tester', () => {
  const cfg = { ...DEF, need:1 };
  const W = { a:['2027-01-01','2027-01-04','2027-01-18'].map((day,id) => ({ day, id, sec:1800, sport:'Løp' })) };
  W.a.push({ day:'2027-01-20', id:4, sec:1, sport:'Tur' });
  const B = { a:[
    { m:'vekt', v:80, day:'2027-01-01' },
    { m:'k5', v:1500, day:'2027-01-01' },
    { m:'k5', v:1350, day:'2027-02-01' }
  ] };
  const context = { cfg, W, B, P:[{id:'a'},{id:'b',fri:['2026-01-05','2027-01-04']}], spName:w => w.sport };
  const { runners, frames } = seasonRace(context,'2028-01-01');
  assert.equal(frames.at(-1).day,cfg.end);
  assert.deepEqual(frames.at(-1).points,[7,3]);
  assert.deepEqual(highlights(context,runners[0]),{
    sport:'Løp',month:'2027-01',sessions:3,streak:2,gain:10,improved:'k5',records:[{kind:'k5',best:1350}]
  });
});
