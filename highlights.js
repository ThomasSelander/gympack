import { dt, iso, monday } from './scoring.js';

// Utfordringene bruker bare økter som allerede teller i konkurransen.
export function highlights(cfg, scores, workouts, uid, today) {
  const end = today > cfg.end ? cfg.end : today;
  const start = monday(end);
  const month = end.slice(0, 7);
  const entries = Object.entries(scores);
  let seconds = 0, early = 0, done = 0, ownCount = 0;
  const sports = new Set();
  const totals = ['Uka', 'Måneden', 'Sesongen'].map(label =>
    ({ label, count: 0, seconds: 0, km: 0 }));
  for (const [id, score] of entries) {
    let count = 0;
    for (const w of workouts[id] || []) {
      if (score.why[w.id] !== '' || w.day > end) continue;
      const week = w.day >= start;
      if (week) {
        count++;
        seconds += w.sec;
        if (/^0\d:[0-5]\d$/.test(w.time)) early++;
      }
      if (id !== uid) continue;
      if (week) sports.add(w.sport === 'annet' ? w.own || 'annet' : w.sport);
      for (let i = week ? 0 : 1; i < totals.length; i++) {
        if (i === 1 && !w.day.startsWith(month)) continue;
        totals[i].count++;
        totals[i].seconds += w.sec;
        totals[i].km += w.km || 0;
      }
    }
    if (count >= cfg.need) done++;
    if (id === uid) ownCount = count;
  }
  const weeks = scores[uid]?.wk || {};
  const date = dt(start);
  if (ownCount < cfg.need) date.setDate(date.getDate() - 7);
  let streak = 0;
  while (weeks[iso(date)] >= cfg.need) {
    streak++;
    date.setDate(date.getDate() - 7);
  }
  return { totals, challenges: [
    ['Hele gjengen', 'Nå ukemålet sammen', done, entries.length],
    ['Ti timer', 'Samlet treningstid i timer', seconds / 3600, 10],
    ['Morgenfugler', 'Økter før kl. 10 i gruppa', early, 3],
    ['Stabilitet', 'Dine ukemål på rad', streak, 4],
    ['Variasjon', 'Dine aktivitetstyper denne uka', sports.size, 3],
  ] };
}

export const flightStage = (points, goal) =>
  [10,25,50,75,100,125].filter(n => points * 125 >= n * goal).length;
