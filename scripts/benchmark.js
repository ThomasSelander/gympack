import { DEF, dt, iso, score } from '../scoring.js';

// Same input order on each run, with repeated days and a mix of eligible and short workouts.
const workouts = Array.from({ length: 1000 }, (_, i) => {
  const date = dt(DEF.start);
  date.setDate(date.getDate() + (i * 47) % 175);
  return { id: String(i), day: iso(date), time: i % 2 ? '07:00' : '16:00', sec: i % 7 ? 1800 : 900 };
});
const run = () => score(DEF, [], workouts);
for (let i = 0; i < 20; i++) run();
const times = Array.from({ length: 101 }, () => {
  const start = performance.now();
  run();
  return performance.now() - start;
}).sort((a, b) => a - b);
console.log(`Score (1000 workouts, 101 runs): median ${times[50].toFixed(3)} ms, p95 ${times[95].toFixed(3)} ms`);
