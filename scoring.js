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

export function score(cfg, free, workouts = [], measures = [], replay = false) {
  const first = monday(cfg.start);
  free = [...new Set(free.filter(day=>day>=first&&day<=cfg.end))].slice(0,FREE);
  const t = { n: 0, ses: 0, sec: 0, km: 0, wk: {}, weeklyBonus: {}, why: {}, rec: {}, tp: 0, free };
  const weekly = (w, n) => Math.max(n + (n >= cfg.need ? 1 : 0), free.includes(w) ? FREEP : 0);
  // Dagsendringer beregnes bare ved avspilling. Friuker vises fra mandag.
  if (replay) {
    t.daily = {};
    for (const w of new Set(free)) t.daily[w] = weekly(w, 0);
  }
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
    const n = t.wk[week];
    if (n >= cfg.need && !(week in t.weeklyBonus) && weekly(week, n) > weekly(week, 0)) {
      t.weeklyBonus[week] = w.id;
    }
    if (replay) {
      const gain = weekly(week, n) - weekly(week, n - 1);
      if (gain) t.daily[day] = (t.daily[day] || 0) + gain;
    }
    t.ses++;
    t.sec += w.sec;
    t.km += w.km || 0;
  }

  for (const week of new Set([...Object.keys(t.wk), ...free])) {
    const count = t.wk[week] || 0;
    t.n += weekly(week, count);
  }

  // Første måned setter grunnlaget. Bare månedens beste delte resultat teller.
  for (const k of TEST) {
    const better = (a, b) => k === 'k5' ? a < b : a > b;
    const best = {}, results = {};
    for (const x of measures) {
      if (x.m !== k || !okDay(x.day) || !isFinite(x.v) || x.day > cfg.end) continue;
      const month = x.day.slice(0, 7);
      if (replay) (results[month] ??= []).push(x);
      if (!(month in best) || better(x.v, best[month])) best[month] = x.v;
    }
    let top = null;
    for (const month of Object.keys(best).sort()) {
      if (top !== null && !better(best[month], top)) continue;
      if (top !== null && month >= cfg.start.slice(0, 7)) {
        t.rec[month + k] = 1;
        t.tp++;
        if (replay) {
          const first = results[month].filter(x => better(x.v, top)).map(x => x.day).sort()[0];
          t.daily[first] = (t.daily[first] || 0) + 1;
        }
      }
      top = best[month];
    }
    t.rec[k] = top;
  }
  t.n += t.tp;
  return t;
}

// Sidekonkurranser bruker egne påmeldinger og endrer aldri sesongpoengene.
export const events = {
  steps: ['Skrittkampen', 'skritt', 0],
  km: ['Kilometerjakten', 'km', 0],
  stable: ['Stabilitet', 'uker', 0],
  climb: ['Everest', 'm', 8849],
  team: ['Lagkamp', 'økter', 0],
  earth: ['Jorda rundt', 'km', 40075],
};
export function sideValue(event, cfg, workouts, health, today) {
  const inside = w => w.day >= event.start && w.day <= event.end && w.day <= today;
  if (event.kind === 'steps') {
    const days = health.filter(w => inside(w) && Number.isFinite(w.steps) && w.steps >= 0);
    return days.length ? days.reduce((s,w) => s+w.steps,0) : null;
  }
  const all = workouts.filter(inside);
  if (event.kind === 'team' || event.kind === 'stable') {
    const rules = {...cfg,start:event.start,end:event.end};
    for (const key of ['minMin','maxDay','maxWeek','need']) {
      const value = event[key];
      if (Number.isInteger(value) && value >= (key==='minMin'?0:1)) rules[key]=value;
    }
    const s = score(rules, [], all);
    return event.kind === 'team' ? s.ses : Object.values(s.wk).filter(n=>n>=rules.need).length;
  }
  const field = event.kind === 'climb' ? 'elev' : 'km';
  return all.reduce((sum,w)=>sum+(Number.isFinite(w[field]) ? Math.max(0,w[field]) : 0),0);
}
