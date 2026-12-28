import assert from 'node:assert/strict';
import test from 'node:test';
import { score, DEF } from '../scoring.js';
import { flightStage, highlights } from '../highlights.js';

test('Milepæler følger sesongens mål', () => {
  assert.deepEqual([0,9,10,25,50,75,100,125].map(n => flightStage(n,125)), [0,0,1,2,3,4,5,6]);
  assert.equal(flightStage(20, 100), 2);
});

test('Utfordringer utelater avviste og fremtidige økter og skiller uke fra måned', () => {
  const entries = ['2026-12-31','2027-01-01','2027-01-01','2027-01-01','2027-01-03'].map((day,id) =>
    ({id:String(id), day, time:'09:30', sec:3600, sport:String(id)}));
  const mine = score(DEF, [], entries);
  const {totals, challenges} = highlights(DEF, {a:mine,b:score(DEF,[],entries)}, {a:entries,b:entries}, 'a','2027-01-02');
  assert.deepEqual(totals.map(t => t.count),[3,2,3]);
  assert.deepEqual(challenges.map(c => c[2]), [2,6,6,1,3]);
  assert.equal(mine.n,5);
});
