// Felles sesongregler. Datoer er lokale kalenderdager, også ved overgang til sommertid.
export const DEF = { start: '2026-12-28', end: '2027-06-20', goal: 125, minMin: 20, maxDay: 2, maxWeek: 5, need: 3 };
export const FREE = 2, FREEP = 3, TEST = ['k5', 'push', 'sq'];
export const p2 = n => String(n).padStart(2, '0');
export const iso = d => d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate());
export const okDay = s => /^\d{4}-\d\d-\d\d$/.test(s);

export function dt(s) {
  const [year, month, day] = String(s).split('-').map(Number);
  return new Date(year, month - 1, day);
}

export function monday(s) {
  const d = dt(s);
  d.setDate(d.getDate() - (d.getDay() + 6) % 7);
  return iso(d);
}

export function score(cfg, free, workouts = [], measures = []) {
  const t = { n: 0, ses: 0, sec: 0, km: 0, wk: {}, why: {}, rec: {}, tp: 0, free };
  const ordered = workouts.map(w => ({ w, key: w.day + w.time + w.id }));
  ordered.sort((a, b) => a.key.localeCompare(b.key));
  let day, week, countToday;
  for (const { w } of ordered) {
    if (day !== w.day) {
      day = w.day;
      countToday = 0;
      week = monday(day);
    }
    t.why[w.id] = w.day < cfg.start || w.day > cfg.end ? 'Teller ikke: utenfor sesongen'
      : w.sec < cfg.minMin * 60 ? `Teller ikke: under ${cfg.minMin} minutter`
      : countToday >= cfg.maxDay ? `Teller ikke: maks ${cfg.maxDay} per dag`
      : (t.wk[week] || 0) >= cfg.maxWeek ? `Teller ikke: maks ${cfg.maxWeek} per uke`
      : '';
    if (t.why[w.id]) continue;
    countToday++;
    t.wk[week] = (t.wk[week] || 0) + 1;
    t.ses++;
    t.sec += w.sec;
    t.km += w.km || 0;
  }

  for (const week of new Set([...Object.keys(t.wk), ...free])) {
    const count = t.wk[week] || 0;
    t.n += Math.max(count + (count >= cfg.need ? 1 : 0), free.includes(week) ? FREEP : 0);
  }

  // Første måned setter grunnlaget. Bare månedens beste delte resultat teller.
  for (const k of TEST) {
    const better = (a, b) => k === 'k5' ? a < b : a > b;
    const best = {};
    for (const x of measures) {
      if (x.m !== k || !okDay(x.day) || !isFinite(x.v) || x.day > cfg.end) continue;
      const month = x.day.slice(0, 7);
      if (!(month in best) || better(x.v, best[month])) best[month] = x.v;
    }
    let top = null;
    for (const month of Object.keys(best).sort()) {
      if (top !== null && !better(best[month], top)) continue;
      if (top !== null && month >= cfg.start.slice(0, 7)) {
        t.rec[month + k] = 1;
        t.tp++;
      }
      top = best[month];
    }
    t.rec[k] = top;
  }
  t.n += t.tp;
  return t;
}
