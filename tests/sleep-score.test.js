import test from 'node:test';
import assert from 'node:assert/strict';
import { estimate, fillScores } from '../supabase/functions/health/score.js';

const night = (h, rem, awake) => ({ sleep: h * 3600, rem: h * 3600 * rem, awake: awake * 60 });

test('beregnet søvnscore følger lengde, REM og våkentid', () => {
  assert.equal(estimate(night(8, 0.21, 0)), 90);
  assert.ok(estimate(night(8, 0.21, 10)) > estimate(night(6, 0.21, 10)));
  assert.ok(estimate(night(7, 0.2, 10)) > estimate(night(7, 0.05, 10)));
  assert.ok(estimate(night(7, 0.2, 10)) > estimate(night(7, 0.2, 80)));
  assert.ok(estimate(night(3, 0, 300)) >= 20);
});

test('korte netter og netter uten søvnfaser får ingen score', () => {
  assert.equal(estimate(night(2.9, 0.2, 5)), null);
  assert.equal(estimate({ sleep: 28800 }), null);
});

test('score fylles bare inn framover og aldri for klokker som gir score selv', () => {
  const rows = fillScores([{ day: '2026-12-31', ...night(8, 0.2, 5) }, { day: '2027-01-01', ...night(8, 0.2, 5) }, { day: '2027-01-02', steps: 4000 }]);
  assert.deepEqual(rows.map((r) => [Boolean(r.score), r.est]), [[false, undefined], [true, true], [false, undefined]]);
  const own = fillScores([{ day: '2027-01-01', ...night(8, 0.2, 5) }, { day: '2027-01-02', ...night(8, 0.2, 5), score: 81 }]);
  assert.deepEqual(own.map((r) => r.score), [undefined, 81]);
});
