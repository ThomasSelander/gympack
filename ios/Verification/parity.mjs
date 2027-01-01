import { DEF, score, iso } from '../../scoring.js';
let seed = 42;
function random(n) {
  seed = (Math.imul(1664525, seed) + 1013904223) >>> 0;
  return Math.floor(n * seed / 2 ** 32);
}
const day = () => iso(new Date(2026, 11, 1 + random(235)));
const cases = Array.from({length: 100}, () => {
  const season = {...DEF, minMin: random(30), need: 1 + random(4), maxDay: 1 + random(3), maxWeek: 4 + random(4)};
  const free = ['2027-02-01','2027-02-08'].slice(0,random(3));
  const workouts = Array.from({length: random(300)}, (_,i) => ({
    id: String(i), day: day(), time: String(random(24)).padStart(2,'0') + ':10', sec: 1 + random(2700), km: random(10),
  }));
  const measures = Array.from({length: random(50)}, () => ({m:['k5','push','sq','puls'][random(4)],v:random(100),day:day()}));
  return {season,free,workouts,measures,expected:score(season,free,workouts,measures,true)};
});
process.stdout.write(JSON.stringify(cases));
