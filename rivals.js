import { score, dt, iso, monday, TEST } from './scoring.js';

const skins = ['Klassisk', 'Sideraketter', 'Gullringer', 'Stjernespiss'];
const milestones = [0, .2, .4, .75];
const tests = { k5: '5 km', sq: 'Knebøy på ett minutt', push: 'Push-ups' };
const dateLabel = day => dt(day).toLocaleDateString('nb-NO', { day: 'numeric', month: 'short', year: 'numeric' });

export function rocketLevel(player, points, goal) {
  const unlocked = milestones.filter(x => points >= Math.ceil(goal * x)).length - 1;
  const selected = player?.rocketLevel;
  return Number.isInteger(selected) && selected >= 0 && selected <= unlocked ? selected : unlocked;
}

function totals({ W, B, cfg }, player, replay) {
  const free = (player.fri || []).filter(day => day >= monday(cfg.start) && day <= cfg.end);
  return score(cfg, free, W[player.id], B[player.id], replay);
}

export function seasonRace(context, today = iso(new Date())) {
  const { P, cfg } = context;
  const runners = P.map(player => ({ player, t: totals(context, player, true) }));
  runners.sort((a, b) => b.t.n - a.t.n || b.t.sec - a.t.sec);
  const days = new Set([cfg.start, today > cfg.end ? cfg.end : today < cfg.start ? cfg.start : today]);
  for (const { t } of runners) {
    for (const day of Object.keys(t.daily)) days.add(day);
  }
  const frames = [];
  const cumulative = runners.map(() => 0);
  for (const day of [...days].sort()) {
    const points = runners.map(({ t }, i) => (cumulative[i] += t.daily[day] || 0));
    frames.push({ day, points });
  }
  for (const runner of runners) runner.rank = 1 + runners.findIndex(r => r.t.n === runner.t.n);
  return { runners, frames };
}

// Behold siste reelle ledelse ved poenglikhet. En delt start teller ikke som forbikjøring.
export function overtakes(frames, index) {
  const behind = new Set();
  let count = 0;
  for (const { points } of frames) {
    points.forEach((n, i) => {
      if (n > points[index]) behind.add(i);
      else if (n < points[index] && behind.delete(i)) count++;
    });
  }
  return count;
}

function favorite(values) {
  const counts = new Map();
  for (const value of values) counts.set(value, (counts.get(value) || 0) + 1);
  return [...counts].sort((a, b) => b[1] - a[1])[0] || [];
}

export function highlights({ cfg, W, B, spName }, { player, t }) {
  const eligible = (W[player.id] || []).filter(w => t.why[w.id] === '').sort((a,b) => a.day.localeCompare(b.day));
  const [sport] = favorite(eligible.map(spName));
  const [month, sessions] = favorite(eligible.map(w => w.day.slice(0, 7)));
  let streak = 0, run = 0, next;
  for (const week of Object.keys(t.wk).sort()) {
    if (t.wk[week] < cfg.need) continue;
    run = next === week ? run + 1 : 1;
    streak = Math.max(streak, run);
    const d = dt(week);
    d.setDate(d.getDate() + 7);
    next = iso(d);
  }
  const records = [];
  let gain = 0, improved;
  for (const kind of TEST) {
    const results = (B[player.id] || []).filter(m => m.m === kind && m.day >= cfg.start && m.day <= cfg.end && Number.isFinite(m.v))
      .sort((a,b) => a.day.localeCompare(b.day));
    if (!results.length) continue;
    const baseline = results[0].v;
    const best = results.reduce((n, m) => kind === 'k5' ? Math.min(n,m.v) : Math.max(n,m.v), baseline);
    records.push({ kind, best });
    const percent = baseline > 0 ? Math.abs(best - baseline) * 100 / baseline : 0;
    if (percent > gain) {
      gain = percent;
      improved = kind;
    }
  }
  return { sport, month, sessions, streak, gain, improved, records };
}

function slides({ cfg, dur, nf }, { runners, frames }, index, stats) {
  const { player, t, rank } = runners[index];
  const finished = iso(new Date()) > cfg.end;
  const leaders = runners.filter(r => r.rank === 1 && r.t.n > 0).map(r => r.player.name);
  return [
    [player.name, t.ses + (t.ses === 1 ? ' tellende økt' : ' tellende økter'), dateLabel(cfg.start) + ' – ' + dateLabel(cfg.end)],
    ['Tid i aktivitet', dur(t.sec), nf(t.km,1) + ' km til sammen'],
    ['Beste måned', stats.month ? dt(stats.month + '-01').toLocaleDateString('nb-NO', { month:'long', year:'numeric' }) : 'Ingen økter ennå',
      stats.sessions ? stats.sessions + (stats.sessions === 1 ? ' økt' : ' økter') + ' · Favorittaktivitet i sesongen: ' + stats.sport : ''],
    ['Lengste rekke', stats.streak + (stats.streak === 1 ? ' uke' : ' uker'), 'Med minst ' + cfg.need + (cfg.need === 1 ? ' tellende økt' : ' tellende økter') + ' hver uke'],
    ['Forbikjøringer', String(overtakes(frames, index)), 'Målt ved slutten av hver dag'],
    ['Største fremgang', stats.improved ? nf(stats.gain,1) + ' %' : 'Ingen forbedring ennå',
      stats.improved ? tests[stats.improved] + ' · Fra første til beste delte resultat' : 'Basert på delte formtester'],
    [finished ? 'Sluttplassering' : 'Plassering så langt', rank + '. plass', t.n + ' poeng · ' + (t.n >= cfg.goal ? 'Månelanding!' : (cfg.goal - t.n) + ' poeng til månen')],
    [finished ? 'Vinner av sesongen' : 'I ledelsen', leaders.join(' og ') || 'Ingen poeng ennå', runners[0].t.n + ' poeng']
  ];
}

export function openRivals(context, uid, mode = 'profile') {
  const { cfg, me, history = [], col, ship, h, dur, nf, avatar, db, ro } = context;
  const race = seasonRace(context);
  const { runners, frames } = race;
  if (!runners.length) return;
  let index = Math.max(0, runners.findIndex(r => r.player.id === uid));
  const mine = runners.find(r => r.player.id === me);
  const dialog = document.createElement('dialog');
  dialog.id = 'rivals';
  dialog.setAttribute('aria-labelledby', 'rv-title');
  document.body.append(dialog);
  const $ = sel => dialog.querySelector(sel);
  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const today = iso(new Date());
  const ended = cfg.end < today;
  const days = Math.round((dt(cfg.end) - dt(today)) / 86400000);
  const rocket = (p, n, level = rocketLevel(p, n, cfg.goal)) => ship(col(p).b, p.name[0].toUpperCase(), false, level);
  const button = (action, label, extra = '') => `<button data-rv="${action}" ${extra}>${label}</button>`;
  const row = (key, value) => `<div class="rv-row"><span>${h(key)}</span><strong>${h(value)}</strong></div>`;
  const summary = (r, stats) => {
    const { t, rank } = r;
    return [
      ['Plassering', rank + '. plass'], ['Poeng', t.n], ['Tellende økter', t.ses],
      ['Treningstid', dur(t.sec)], ['Distanse', nf(t.km,1) + ' km'], ['Rekordpoeng', t.tp],
      ['Favorittaktivitet',stats.sport || '–']
    ];
  };
  const meStats = mine && summary(mine,highlights(context,mine));
  let step, timer, sequence, saving = false;
  let selection = mine?.player.rocketLevel;
  const tabs = { profile: 'Profil', race: 'Kappløp', wrapped: 'Wrapped' };

  function profile({ player, t, rank }, stats) {
    const self = player.id === me;
    const target = self ? { ...player, rocketLevel: selection } : player;
    const badges = [t.ses > 0 && 'Første økt', stats.streak >= 4 && 'Fire uker på rad', t.tp > 0 && 'Rekordjeger', t.n >= cfg.goal && 'Månelanding'].filter(Boolean);
    const unlocked = rocketLevel(null, t.n, cfg.goal);
    const compare = !self && mine;
    const chooser = runners.length > 1 ? `<label>Velg deltaker<select id="rv-choose">${runners.map(({player:p},i) =>
      `<option value="${i}" ${i === index ? 'selected' : ''}>${h(p.name)}${p.id === me ? ' (meg)' : ''}</option>`).join('')}</select></label>` : '';
    const previous = history.filter(s => s.end < cfg.start).map(season => {
      const totalsFor = p => totals({ ...context, cfg: season }, p).n;
      const points = totalsFor(player);
      const place = 1 + runners.filter(r => totalsFor(r.player) > points).length;
      return button('past', h(dateLabel(season.start)) + ' · ' + place + '. plass · ' + points + ' p ›', `data-i="${history.indexOf(season)}"`);
    });
    const select = level => (level === -1 ? !Number.isInteger(selection) || selection < 0 || selection > unlocked : selection === level);
    return `${chooser}
      <div class="rv-hero"><span class="initial" style="--person:${col(player).b}">${avatar(player)}</span>
        <div><h3>${h(player.name)}</h3>${rank}. plass · ${t.n} poeng</div>${rocket(target,t.n)}</div>
      ${self && !ro && context.openS ? button('edit','Innstillinger for profil og bilde') : ''}
      <section><h3>${compare ? 'Meg mot ' + h(player.name) : 'Sesongen'}</h3>
        ${compare ? `<div class="rv-metric"><span></span><strong>Meg</strong><strong>${h(player.name)}</strong></div>` : ''}
        ${summary(runners[index],stats).map(([key,val],i) => compare ?
          `<div class="rv-metric"><span>${h(key)}</span><b>${h(meStats[i][1])}</b><b>${h(val)}</b></div>` : row(key,val)).join('')}
      </section>
      <section><h3>Medaljer</h3>${badges.map(b => `<span class="rv-medal">🏅 ${b}</span>`).join('') || 'Logg en tellende økt for første medalje.'}</section>
      <section><h3>Delte sesongrekorder</h3>${stats.records.map(({kind,best}) => row(tests[kind], kind === 'k5' ? dur(best) : best)).join('') || 'Ingen delte formtester.'}</section>
      ${self && !history.some(s => s.start === cfg.start) ? `<section><h3>Min rakett</h3>
        <div class="rv-skins">${skins.map((name,i) => button('skin',
          rocket(player,t.n,i) + name + (i > unlocked ? ' · ' + Math.ceil(milestones[i] * cfg.goal) + ' p' : ''),
          `data-i="${i}" aria-pressed="${select(i)}" ${ro || i > unlocked ? 'disabled' : ''}`)).join('')}</div>
        ${button('skin','Velg høyeste nivå automatisk',`data-i="-1" aria-pressed="${select(-1)}" ${ro ? 'disabled' : ''}`)}
        <span role="status"></span></section>` : ''}
      ${previous.length ? `<section><h3>Tidligere sesonger</h3>${previous.join('')}</section>` : ''}`;
  }

  function replay() {
    const rankButtons = runners.map(({ player, rank, t }, i) => {
      if (rank > 3 && Math.abs(index - i) > 1 && i !== index) return '';
      const gap = t.n - runners[index].t.n;
      const medal = t.n > 0 && rank <= 3 ? ['🥇','🥈','🥉'][rank - 1] : rank + '.';
      return button('player', `${medal} ${h(player.name)} · ${t.n} p ${i === index ? '' : '(' + (gap > 0 ? '+' : '') + gap + ')'}`, `data-i="${i}"`);
    }).join('');
    return `<div class="rv-sky"><strong id="rv-day"></strong>
      ${runners.map(({ player }) => `<div class="rv-lane"><div class="rv-row">${h(player.name)}<b></b></div><div><i></i></div></div>`).join('')}
      </div>${controls()}<section><h3>Pallen og nærmeste rivaler</h3>
      <span>Forskjell i poeng mot ${h(runners[index].player.name)} · ${ended ? 'Sesongen er ferdig' : days === 0 ? 'Siste dag' : days + ' dager igjen'}</span>
      ${rankButtons}</section>`;
  }

  function controls() {
    if (sequence.length < 2) return '';
    return `<div class="rv-controls">
      <input type="range" min="0" max="${sequence.length - 1}" value="0" aria-label="Velg tidspunkt">
      ${button('prev', 'Forrige')}${button('play', 'Spill av')}${button('next','Neste')}
    </div>`;
  }

  function paint() {
    if (mode === 'race') {
      const { day, points } = sequence[step];
      $('#rv-day').textContent = dateLabel(day);
      dialog.querySelectorAll('.rv-lane').forEach((lane,i) => {
        lane.querySelector('b').textContent = points[i] + ' p';
        const token = lane.querySelector('i');
        token.style.left = points[i] * 100 / Math.max(1,runners[0].t.n) + '%';
        const p = runners[i].player;
        const level = rocketLevel(p, points[i], cfg.goal);
        if (token.dataset.level !== String(level)) {
          token.innerHTML = rocket(p, points[i]);
          token.dataset.level = level;
        }
      });
    } else {
      const [title, value, note] = sequence[step];
      const { player, t } = runners[step === sequence.length - 1 ? 0 : index];
      const landing = step >= sequence.length - 2 && t.n >= cfg.goal;
      $('.rv-story').innerHTML = `<span>GYMPACK WRAPPED · ${step + 1}/${sequence.length}</span>
        <div class="${landing ? 'rv-land' : ''}">${rocket(player,t.n)}</div>
        <h3>${h(title)}</h3><strong>${h(value)}</strong><p>${h(note)}</p>`;
    }
    if (sequence.length < 2) return;
    $('input').value = step;
    $('input').setAttribute('aria-valuetext', mode === 'race' ? dateLabel(sequence[step].day) : sequence[step][0]);
    $('[data-rv=prev]').disabled = step === 0;
    $('[data-rv=next]').disabled = step === sequence.length - 1;
    $('[data-rv=play]').textContent = timer ? 'Pause' : step === sequence.length - 1 ? 'På nytt' : 'Spill av';
  }

  function seek(value, play = false) {
    clearInterval(timer);
    timer = null;
    step = Math.max(0, Math.min(sequence.length - 1, value));
    if (play && step < sequence.length - 1) {
      timer = setInterval(() => seek(step + 1, true), mode === 'race' ? Math.max(300, Math.min(1400, 18000 / sequence.length)) : 5000);
    }
    paint();
  }

  function render() {
    clearInterval(timer);
    const runner = runners[index];
    const stats = highlights(context, runner);
    sequence = mode === 'race' ? frames : slides(context,race,index,stats);
    dialog.innerHTML = `<div class="dh"><h2 id="rv-title">${mode === 'wrapped' ? 'GymPack Wrapped' : tabs[mode]}</h2>${button('close','×','aria-label="Lukk"')}</div>
      <div class="df"><div class="g3">${Object.entries(tabs).map(([key,label]) => button(key,label,`aria-pressed="${mode === key}"`)).join('')}</div>
      ${mode === 'profile' ? profile(runner,stats) : mode === 'race' ? replay() : '<div class="rv-sky rv-story"></div>' + controls()}</div>`;
    dialog.scrollTop = 0;
    if (mode !== 'profile') seek(0,!reduced);
  }

  dialog.oninput = e => {
    if (e.target.type === 'range') seek(Number(e.target.value));
  };
  dialog.onchange = e => {
    if (e.target.id === 'rv-choose') {
      index = Number(e.target.value);
      render();
      $('#rv-choose').focus();
    }
  };
  dialog.onclick = async e => {
    const b = e.target.closest('[data-rv]');
    if (!b) return;
    const action = b.dataset.rv, i = Number(b.dataset.i);
    if (action === 'close') dialog.close();
    else if (action === 'edit') { dialog.close(); context.openS(); }
    else if (action === 'play') seek(!timer && step === sequence.length - 1 ? 0 : step,!timer);
    else if (action === 'prev' || action === 'next') seek(step + (action === 'prev' ? -1 : 1));
    else if (action === 'past') {
      const id = runners[index].player.id;
      dialog.close();
      openRivals({ ...context,cfg:history[i] },id,'wrapped');
    } else if (action === 'skin' && !saving && !ro && runners[index] === mine) {
      saving = true;
      const status = $('[role=status]');
      status.textContent = 'Lagrer …';
      try {
        await db.doc('players/' + me).update({ rocketLevel:i });
        selection = i;
        if (status.isConnected) {
          dialog.querySelectorAll('[data-rv=skin]').forEach(el => el.setAttribute('aria-pressed', el === b));
          $('.rv-hero svg').outerHTML = rocket({ ...mine.player, rocketLevel:i }, mine.t.n);
          status.textContent = 'Raketten er lagret.';
        }
      } catch {
        status.textContent = 'Kunne ikke lagre raketten. Prøv igjen.';
      } finally { saving = false; }
    } else if (Object.hasOwn(tabs,action) || action === 'player') {
      if (action === 'player') index = i;
      mode = action === 'player' ? 'profile' : action;
      render();
      $('[aria-pressed=true]').focus();
    }
  };
  dialog.onclose = () => { clearInterval(timer); dialog.remove(); };
  render();
  dialog.showModal();
}
