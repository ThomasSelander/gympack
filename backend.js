/* Innlogging, database, bilder og varsler. Gir appen samme grensesnitt som den hadde i Claude (window.claude.use). */
(() => {
const BR = window.BR || {}, $ = i => document.getElementById(i);
const iphone = /iPhone|iPad/.test(navigator.userAgent), app = navigator.standalone || matchMedia('(display-mode: standalone)').matches;
document.body.insertAdjacentHTML('beforeend', `<style>
#gate{position:fixed;inset:0;z-index:50;overflow:auto;background:var(--bg);color:var(--ink);display:grid;place-items:center;grid-template-columns:minmax(0,1fr);padding:calc(22px + var(--st)) 22px calc(22px + var(--sb))}
#gate form,#gate section{width:min(440px,100%);display:grid;gap:18px}
#gate label{font-weight:600;font-size:15px;display:grid;gap:6px}
#gate input{background:var(--surface);border:0;border-radius:14px;padding-inline:16px;font-weight:400}
#gate ol{margin:0;padding-left:22px;display:grid;gap:6px}
#gate .alt{border:0;color:var(--btn)}
#gate [role=status]:empty{display:none}
#gate img{width:80px;border-radius:18px}
.g-brand{min-height:184px;display:grid;align-content:end;justify-items:start;padding:20px;position:relative;overflow:hidden;border-radius:26px;color:white;background-color:#0e424c}
.g-brand strong{font-size:clamp(1.6rem,8vw,2.2rem);letter-spacing:-.04em;line-height:1.2}
.g-brand span{font-weight:600;font-size:.95rem}
.g-brand svg{width:19%;max-height:110px;position:absolute;left:62%;top:21%;transform:rotate(23deg)}
.g-brand>*{z-index:1}
</style><div id="gate"><section role="status">Åpner GymPack …</section></div>`);
const gate = $('gate');
$('app').inert = true;
const brand = `<div class="night-sky g-brand"><strong>GymPack</strong><span>Til månen sammen</span>
<svg viewBox="0 0 64 118" aria-hidden="true"><path fill="#ff852f" d="M18 85Q32 144 46 85M20 54Q2 67 2 94L21 87M44 54Q62 67 62 94L43 87"/><path fill="#fff" d="M32 1Q4 29 18 90H46Q60 29 32 1"/><path fill="#ff852f" d="M32 1Q22 11 18 24H46Q42 11 32 1M16 72H48L47 78H17Z"/><circle cx="32" cy="46" r="12" fill="#102f43" stroke="#ff852f" stroke-width="4"/><circle cx="29" cy="42" r="3" fill="#b1ebfb"/></svg></div>`;
if (!BR.url || !BR.key) { gate.innerHTML = '<section><img src="icon-192.png?v=2" alt=""><h2>Nesten klar</h2><p>Appen er ikke koblet til databasen ennå.</p></section>'; return }
const sb = window.supabase.createClient(BR.url, BR.key), D = new Map(), subs = new Set();
let uid = null, open, fail = false; const ready = new Promise(r => open = r);
const no = m => m && /credentials/i.test(m) ? 'Feil e-post eller passord.' : /registered/i.test(m || '') ? 'E-posten er i bruk. Trykk «Logg inn» i stedet.' : /password/i.test(m || '') ? 'Passordet må ha minst 8 tegn.' : /rate|many/i.test(m || '') ? 'For mange forsøk. Vent litt og prøv igjen.' : 'Det gikk ikke. Sjekk nettet og prøv igjen.';

/* Database: én lokal kopi, holdt oppdatert med realtime */
const err = e => ({ code: e?.code === '42501' ? 'invalid_argument' : 'unavailable', message: e?.message || '' });
const freeze = o => { if (o && typeof o === 'object' && !Object.isFrozen(o)) { Object.values(o).forEach(freeze); Object.freeze(o) } return o };
const meta = { fromCache: false, hasPendingWrites: false };
const one = p => { const d = D.get(p); return { id: p.split('/').pop(), exists: !!d, data: () => d, metadata: meta } };
const many = c => { const n = c.split('/').length + 1, docs = [...D.keys()].filter(k => k.startsWith(c + '/') && k.split('/').length === n).sort().map(one); return { docs, size: docs.length, empty: !docs.length, docChanges: () => [], metadata: meta } };
const tell = p => { for (const s of subs) if (!p || (s.col ? p.startsWith(s.path + '/') : s.path === p)) s.fn(s.col ? many(s.path) : one(s.path)) };
const listen = (path, col, fn) => { const s = { path, col, fn }; subs.add(s); queueMicrotask(() => subs.has(s) && fn(col ? many(path) : one(path))); return () => subs.delete(s) };
const merge = (a, b) => { const o = { ...a }; for (const k in b) o[k] = b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) && o[k] && typeof o[k] === 'object' && !Array.isArray(o[k]) ? merge(o[k], b[k]) : b[k]; return o };
/* Kun bekreftede, egne økter. Nøkkelen er lokal og kan ikke eksporteres. */
const cacheName = 'gympack-logg-' + BR.url;
let generation = 0;
async function localLog(operation) {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open(cacheName, 1);
    request.onupgradeneeded = () => request.result.createObjectStore('logg');
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction('logg', 'readwrite');
      const result = operation(tx.objectStore('logg'));
      tx.oncomplete = () => resolve(result?.result);
      tx.onabort = () => reject(tx.error);
    });
  } finally { db.close() }
}
function forgetLog() {
  generation++;
  return localLog(store => store.clear()).catch(() => {});
}
async function rememberLog() {
  if (!uid || !D.has('players/' + uid)) return forgetLog();
  const revision = ++generation, owner = uid;
  const items = many('workouts/' + owner + '/items').docs.map(doc => {
    const { day, title, sec } = doc.data();
    return { day, title, sec };
  }).sort((a,b) => String(b.day).localeCompare(String(a.day))).slice(0,100);
  const key = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt','decrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new TextEncoder().encode(JSON.stringify({ owner, items, time: Date.now() }));
  const encrypted = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, data);
  await localLog(store => revision === generation && store.put({ key, iv, encrypted }, 'mine'));
}
async function readLog() {
  const entry = await localLog(store => store.get('mine'));
  if (!entry) return;
  const bytes = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: entry.iv }, entry.key, entry.encrypted);
  const log = JSON.parse(new TextDecoder().decode(bytes));
  if (log.owner !== uid || Date.now() - log.time > 7 * 86400000) { await forgetLog(); return }
  return log;
}
async function unavailable() {
  const log = await readLog().catch(() => null);
  gate.innerHTML = '<section><h2>Får ikke kontakt</h2><p>Sjekk nettet og prøv igjen.</p><button class="go">Prøv igjen</button><ol></ol></section>';
  if (log) {
    gate.querySelector('h2').textContent = 'Mine økter · frakoblet';
    gate.querySelector('p').textContent = 'Sist oppdatert ' + new Date(log.time).toLocaleString('nb-NO') + '. Kun lesing.';
    for (const item of log.items) {
      const row = document.createElement('li');
      row.textContent = item.day + ' · ' + item.title + ' · ' + Math.round(item.sec / 60) + ' min';
      gate.querySelector('ol').append(row);
    }
  }
  const retry = () => location.reload();
  gate.querySelector('button').onclick = retry;
  window.addEventListener('online', retry, { once: true });
}

let writes = 0, logChanged = false;
async function save(p, d) {
  if (!navigator.onLine) throw err();
  writes++;
  try {
    await persist(p, d);
    if (p.startsWith('workouts/' + uid + '/items/')) logChanged = true;
  }
  finally {
    writes--;
    if (!writes && logChanged) {
      logChanged = false;
      rememberLog().catch(() => {});
    }
  }
}
async function persist(p, d) {
  const old = D.get(p); if (d) D.set(p, freeze(JSON.parse(JSON.stringify(d)))); else D.delete(p); tell(p);
  try {
    const { error } = d ? await sb.from('docs').upsert({ path: p, data: d, updated_at: new Date().toISOString() }) : await sb.from('docs').delete().eq('path', p);
    if (error) throw error;
  } catch (error) { if (old) D.set(p, old); else D.delete(p); tell(p); throw err(error) }
}
const doc = p => ({ id: p.split('/').pop(), path: p, get: async () => one(p), set: d => save(p, d), update: d => D.has(p) ? save(p, merge(D.get(p), d)) : Promise.reject({ code: 'invalid_argument' }), delete: () => save(p, null), onSnapshot: f => listen(p, false, f), collection: c => col(p + '/' + c) });
const col = c => ({ path: c, doc: i => doc(c + '/' + (i || crypto.randomUUID())), get: async () => many(c), onSnapshot: f => listen(c, true, f) });
async function load() {
  const all = new Map(); for (let last = ''; ;) { const { data, error } = await sb.from('docs').select('path,data').gt('path', last).order('path').limit(1000); if (error) throw error; data.forEach(r => all.set(r.path, freeze(r.data))); if (data.length < 1000) break; last = data.at(-1).path }
  D.clear(); all.forEach((v, k) => D.set(k, v)); tell();
  if (!writes) rememberLog().catch(() => {});
}

/* Bilder: midlertidige lenker fra en lukket mappe */
const urls = new Map(), sign = id => { const c = urls.get(id); if (c && c.t > Date.now()) return c.p; const p = sb.storage.from('photos').createSignedUrl(id, 86400).then(r => { if (r.error) { urls.delete(id); throw r.error } return r.data.signedUrl }); urls.set(id, { p, t: Date.now() + 8e7 }); return p };
const paint = () => document.querySelectorAll('img[data-blob]').forEach(i => { const id = i.dataset.blob; if (i._b === id) return; i._b = id; if (id) sign(id).then(u => { if (i.dataset.blob === id) i.src = u }).catch(() => i._b = null) });
const assets = { async upload(b, profile = false) { const id = `${uid}_${profile ? 'profile_' : ''}${crypto.randomUUID()}.jpg`, { error } = await sb.storage.from('photos').upload(id, b, { contentType: b.type || 'image/jpeg' }); if (error) throw { code: 'unavailable', message: error.message }; return { id } }, async delete(id) { await sb.storage.from('photos').remove([id]) } };

/* Varsler */
const fnUrl = BR.url + '/functions/v1/remind', b64 = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
const push = {
  supported: 'serviceWorker' in navigator && 'PushManager' in window, needsHome: iphone && !app,
  async on() { return this.supported && Notification.permission === 'granted' && !!(await (await navigator.serviceWorker.ready).pushManager.getSubscription()) },
  async disable() {
    const sub = await (await navigator.serviceWorker.ready).pushManager.getSubscription();
    if (!sub) return;
    const { error } = await sb.from('push_subs').delete().eq('endpoint', sub.endpoint);
    if (error) throw error;
    await sub.unsubscribe();
  },
  async enable() {
    if (await Notification.requestPermission() !== 'granted') throw new Error('Varsler er slått av for appen. Slå dem på i Innstillinger på telefonen.');
    const reg = await navigator.serviceWorker.ready, { key } = await (await fetch(fnUrl, { headers: { apikey: BR.key } })).json();
    const s = await reg.pushManager.getSubscription() || await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: b64(key) }), j = s.toJSON();
    const { error } = await sb.from('push_subs').upsert({ endpoint: j.endpoint, sub: { endpoint: j.endpoint, keys: j.keys } }); if (error) throw error;
    const { data } = await sb.auth.getSession(); await fetch(fnUrl, { method: 'POST', headers: { apikey: BR.key, authorization: 'Bearer ' + data.session.access_token, 'content-type': 'application/json' }, body: '{}' });
  }
};
const rpc = async (n, a) => { const { data, error } = await sb.rpc(n, a); if (error || !data) throw error || new Error(n); return data };
/* Søvn og skritt */
const hUrl = BR.url + '/functions/v1/health', hCall = async body => { const { data } = await sb.auth.getSession(), r = await fetch(hUrl, { method: 'POST', headers: { apikey: BR.key, authorization: 'Bearer ' + data.session.access_token, 'content-type': 'application/json' }, body: JSON.stringify(body) }), j = await r.json(); if (!r.ok) throw new Error(j.error || 'Det gikk ikke. Prøv igjen.'); return j };
const health = { url: hUrl, load, status: () => rpc('health_status'), share: show => rpc('health_share', { show }), key: () => rpc('health_apple_key'), auto: show => rpc('health_auto', { show }), insights: show => rpc('health_insights', { show }), off: kind => rpc('health_off', { kind }), manual: (day, steps, sleep) => rpc('health_manual', { day, steps, sleep }), garmin: key => hCall({ op: 'connect', key }).catch(e => { throw e instanceof TypeError ? new Error('Får ikke kontakt. Sjekk nettet og prøv igjen.') : e }), sync: () => hCall({ op: 'sync' }) };
async function deleteAccount(password) {
  const { data: { session } } = await sb.auth.getSession();
  if (!session || session.user.id !== uid) throw new Error('Logg inn på nytt.');
  const response = await fetch(BR.url + '/functions/v1/delete-account', {
    method: 'POST', redirect: 'error',
    headers: { apikey: BR.key, authorization: 'Bearer ' + session.access_token, 'content-type': 'application/json' },
    body: JSON.stringify({ password }),
  }).catch(() => null);
  const result = await response?.json().catch(() => null);
  if (!response?.ok || result?.ok !== true) {
    const messages = { 400: 'Passordet stemmer ikke.', 401: 'Logg inn på nytt.', 429: 'Vent litt og prøv igjen.' };
    throw new Error(messages[response?.status] || 'Kunne ikke bekrefte sletting. Prøv igjen senere.');
  }
  sessionStorage.removeItem('kode');
  uid = null;
  await forgetLog();
  await sb.auth.signOut({ scope: 'local' });
  location.reload();
}
window.BRapp = { push, health, deleteAccount, owner: false, code: '', async fresh() { this.code = await rpc('invite_code', { fresh: true }) }, async remove(u) { await rpc('remove_member', { uid: u }); D.delete('players/' + u); tell('players/' + u); this.code = await rpc('invite_code') }, async logout() { uid = null; await forgetLog(); await sb.auth.signOut(); location.reload() } };
window.claude = { use: async n => { if (n === 'ui') return null; await ready; return n === 'db' ? { doc, collection: col } : n === 'user' ? { id: async () => uid, can: async () => true } : n === 'assets' ? assets : null } };

/* Innlogging */
const inviteCode = value => value.trim().toLowerCase().match(/^(?:.*#bli-)?([a-z0-9]{6,20})$/)?.[1] || '';
const fromLink = location.hash.startsWith('#bli-') && inviteCode(location.hash);
const inv = fromLink || inviteCode(sessionStorage.kode || '');
if (fromLink) { sessionStorage.kode = inv; history.replaceState(null, '', location.pathname) }
function login() {
  if (iphone && !app && !sessionStorage.br) {
    gate.innerHTML = '<section>' + brand + '<h2>Legg appen på hjemskjermen</h2><ol><li>Trykk Del-knappen i Safari.</li><li>Velg «Legg til på Hjem-skjerm».</li><li>Åpne GymPack fra hjemskjermen og logg inn der.</li></ol><p class="soft small">Varsler virker bare når du åpner den derfra.</p>' + (inv ? `<div style="background:var(--field);border-radius:14px;padding:14px;display:grid;gap:8px"><p>Du er invitert. Gruppekoden din er <b>${inv}</b>. Den trenger du når du lager bruker.</p><button class="go" type="button" id="g-copy">Kopier koden</button></div>` : '') + '<button class="alt" type="button" id="g-web">Fortsett i nettleseren</button></section>';
    if (inv) $('g-copy').onclick = e => navigator.clipboard.writeText(inv).then(() => e.target.textContent = 'Kopiert').catch(() => {});
    $('g-web').onclick = () => { sessionStorage.br = 1; login() }; return;
  }
  const form = up => {
    gate.innerHTML = `<form>${brand}<h2>${up ? 'Lag bruker' : 'Logg inn'}</h2><label>E-post<input id="g-mail" type="email" placeholder="navn@eksempel.no" autocomplete="username" required></label><label>Passord<input id="g-pass" type="password" placeholder="Passord" autocomplete="${up ? 'new' : 'current'}-password" minlength="8" required></label>${up ? '<label>Gruppekode<input id="g-code" placeholder="Lim inn kode eller invitasjonslenke" autocomplete="off" autocapitalize="none" value="' + inv + '" required></label>' : ''}<p class="small" role="status">${up ? 'Velg et passord med minst 8 tegn.' : ''}</p><button class="go">${up ? 'Lag bruker' : 'Logg inn'}</button><button class="alt" type="button">${up ? 'Jeg har allerede en bruker' : 'Har du en invitasjon? Lag bruker'}</button></form>`;
    const f = gate.firstChild, st = f.querySelector('[role=status]'), go = f.querySelector('.go');
    f.querySelector('.alt').onclick = () => form(!up);
    f.onsubmit = async e => {
      e.preventDefault(); const c = { email: $('g-mail').value.trim(), password: $('g-pass').value }; st.textContent = 'Et øyeblikk.'; go.disabled = true;
      try {
        if (up && !inviteCode($('g-code').value)) { st.textContent = 'Sjekk gruppekoden i invitasjonen.'; go.disabled = false; return }
        if (up) { const r = await fetch(BR.url + '/functions/v1/join', { method: 'POST', headers: { apikey: BR.key, 'content-type': 'application/json' }, body: JSON.stringify({ ...c, code: inviteCode($('g-code').value) }) }), j = await r.json(); if (!j.ok) { st.textContent = j.error || no(); go.disabled = false; return } }
        const { error } = await sb.auth.signInWithPassword(c); if (!error) return boot(); st.textContent = no(error.message);
      } catch { st.textContent = no() }
      go.disabled = false;
    };
  };
  form(!!inv);
}
function code() {
  gate.innerHTML = `<form>${brand}<h2>Bli med i gruppa</h2><label>Gruppekode<input id="g-code" autocomplete="off" autocapitalize="none" placeholder="Lim inn kode eller invitasjonslenke" value="${inv}" required></label><p class="small" role="status"></p><button class="go">Bli med i gruppa</button><button class="alt" type="button" data-act="logout">Logg ut</button><button class="alt" type="button" data-act="deleteAccount">Slett konto</button></form>`;
  gate.firstChild.onsubmit = async e => {
    e.preventDefault();
    const { data, error } = await sb.rpc('join_group', { code: inviteCode($('g-code').value) });
    if (data) return boot();
    gate.querySelector('[role=status]').textContent = error ? no() : 'Feil gruppekode.';
  };
}
async function boot() {
  const { data: { session } } = await sb.auth.getSession(); if (!session) { await forgetLog(); return login() }
  uid = session.user.id;
  if (!navigator.onLine) return unavailable();
  try {
    const { data, error } = await sb.from('members').select('user_id'); if (error) throw error; if (!data.length) { await forgetLog(); return code() }
    await load();
  } catch (error) {
    if (error?.code === '42501' || error?.code === 'PGRST301') await forgetLog();
    return unavailable();
  }
  window.addEventListener('online', () => load().catch(() => {}));
  sb.rpc('invite_code').then(({ data }) => { if (data) { BRapp.owner = true; BRapp.code = data; tell() } });
  sb.channel('docs').on('postgres_changes', { event: '*', schema: 'public', table: 'docs' }, m => {
    const p = m.new?.path || m.old?.path; if (!p) return; if (m.eventType === 'DELETE') D.delete(p); else D.set(p, freeze(m.new.data)); tell(p);
  }).subscribe(s => { if (s === 'SUBSCRIBED' && fail) { fail = false; load().catch(() => {}) } else if (s !== 'SUBSCRIBED') fail = true });
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') load().catch(() => {}) });
  new MutationObserver(paint).observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ['data-blob'] });
  sessionStorage.removeItem('kode');
  $('app').inert = false;
  gate.remove(); open();
}
if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
boot();
})();
