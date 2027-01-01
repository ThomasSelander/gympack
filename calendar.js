import { dt, iso, monday, okDay } from './scoring.js';

const sports = ['lop','styrke','sykkel','tur','ski','svom','fotball','yoga','annet'];
const sportColors = ['#ef8139','#8971cb','#169c9b','#61a440','#3696c1','#466bd5','#be6177','#b367b4','#70868c'];
const dateText = (key, options) => dt(key).toLocaleDateString('nb-NO', options);
const validDay = key => typeof key === 'string' && okDay(key) && iso(dt(key)) === key;
const timeText = t => typeof t === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(t) ? t : '';
const before = (a,b) => (a.day + timeText(a.time)).localeCompare(b.day + timeText(b.time))
  || (+a.created || 0) - (+b.created || 0) || a.id.localeCompare(b.id);
const eligible = (p, me) => p.uid === me || p.invited.includes(me);

export function recordLabels(W) {
  const labels = new Map();
  for (const [uid,rows] of Object.entries(W)) {
    const best = new Map();
    for (const w of [...rows].sort(before)) {
      const distance = w.km > 0, n = distance ? +w.km : w.sec;
      if (!Number.isFinite(n) || n <= 0) continue;
      const key = JSON.stringify([w.sport, w.sport === 'annet' ? w.own || '' : '', distance]);
      if (best.has(key) && n > best.get(key)) {
        labels.set(uid + '/' + w.id, distance ? 'Ny rekord · lengste distanse' : 'Ny rekord · lengste varighet');
      }
      best.set(key, Math.max(n, best.get(key) || 0));
    }
  }
  return labels;
}

export function calendarPlans(players, rows) {
  const ids = new Set(players.map(p=>p.id));
  const plans = [], answers = new Map();
  for (const uid of ids) {
    for (const d of rows[uid] || []) {
      if (!/^[\w-]{1,64}$/.test(d.id) || d.id.startsWith('r-')) continue;
      if (!validDay(d.day) || !timeText(d.time) || !sports.includes(d.sport)) continue;
      const path = 'plans/' + uid + '/items/' + d.id;
      const invited = [...new Set(Array.isArray(d.invited) ? d.invited : [])].filter(id=>id!==uid && ids.has(id));
      plans.push({...d,uid,path,invited,title:String(d.title || '').slice(0,80)});
    }
  }
  const lookup = new Map(plans.map(p=>[p.path,p]));
  for (const uid of ids) {
    for (const d of rows[uid] || []) {
      const p = lookup.get(d.plan);
      if (!p || d.id !== 'r-' + p.uid + '-' + p.id || !p.invited.includes(uid)) continue;
      if (d.status === 'yes' || d.status === 'no') answers.set(p.path+'/'+uid,d);
    }
  }
  return {plans:plans.sort(before), answers};
}

export function openCalendar(ctx, page = 'calendar') {
  const { P,W,F,T,me,db,spName,h,avatar,col,dur,nf,plus,can } = ctx;
  const dialog = document.createElement('dialog');
  dialog.className='training-calendar';
  dialog.setAttribute('aria-label','Treningskalender');
  dialog.innerHTML='<div class="dh"><h2>Treningskalender</h2><button aria-label="Lukk" data-action="close">×</button></div><div class="df"></div>';
  document.body.append(dialog);
  const body = dialog.querySelector('.df');
  const today=iso(new Date()), labels=recordLabels(W);
  const person=id=>P.find(p=>p.id===id);
  const list=source=>P.flatMap(p=>(source[p.id]||[]).filter(w=>validDay(w.day)).map(w=>({...w,uid:p.id})));
  const workouts=list(W).map(w=>({...w,meal:false})), meals=list(F).map(m=>({...m,meal:true}));
  const planRows={...ctx.plans};
  let day=today, group=false, busy=false, limit=20, draft=false, message='';
  let schedule=calendarPlans(P,planRows);
  const count=n=>n===1?'1 økt':n+' økter';
  const dots=sport=>`<i class="activity-dot" style="background:${sportColors[sports.indexOf(sport)]||'#70868c'}"></i>`;
  const named=w=>h(w.title||spName(w));
  const segment=(action,items,value)=>`<div class="cal-segment">${items.map(([id,title])=>`<button data-action="${action}" data-key="${id}" aria-pressed="${value===id}">${title}</button>`).join('')}</div>`;
  const ownWorkouts=p=>workouts.filter(w=>w.uid===me && w.day===p.day);
  const linked=(p,id,key)=>workouts.some(w=>w.uid===id&&w.day===p.day&&w.id===key);
  const name=id=>h(person(id)?.name||'Medlem');

  function planCard(p) {
    const mine=p.uid===me, allowed=eligible(p,me);
    const reply=id=>schedule.answers.get(p.path+'/'+id);
    const status=id=>id===p.uid?'yes':reply(id)?.status;
    const key=id=>id===p.uid?p.workout:reply(id)?.workout;
    const completed=id=>status(id)==='yes' && linked(p,id,key(id));
    const people=[p.uid,...p.invited].map(id=>{
      const state=completed(id)?'Gjennomført':status(id)==='yes'?'Blir med':status(id)==='no'?'Kan ikke':'Invitert';
      return `<span>${name(id)} · ${state}</span>`;
    });
    const linkable=ownWorkouts(p);
    return `<article class="cal-card" data-plan="${h(p.path)}">
      <small>${dateText(p.day,{day:'numeric',month:'long',year:'numeric'})} kl. ${p.time} · ${name(p.uid)}</small>
      <h3>${dots(p.sport)}${named(p)}</h3>
      <div class="participants">${people.join('')}</div>
      ${allowed&&!mine?`<div class="cal-actions"><button class="alt" data-action="yes" aria-pressed="${status(me)==='yes'}">Blir med</button><button data-action="no" aria-pressed="${status(me)==='no'}">Kan ikke</button></div>`:''}
      ${allowed&&p.day<=today&&status(me)==='yes'?(linkable.length?`<label>Koble til egen økt<select data-link><option value="">Ingen økt valgt</option>${linkable.map(w=>`<option value="${h(w.id)}" ${key(me)===w.id?'selected':''}>${h(w.time)} · ${named(w)}</option>`).join('')}</select></label>`:'<small>Logg økta under Økter. Du kan koble den til her etterpå.</small>'):''}
      ${mine?'<button class="cancel-plan" data-action="cancel">Slett plan</button>':''}
    </article>`;
  }

  function item(w) {
    const p=person(w.uid), record=!w.meal&&labels.get(w.uid+'/'+w.id);
    const photo=/^[\w.-]{4,120}$/.test(w.photo||'')?`<img class="cal-photo" data-blob="${w.photo}" alt="" loading="lazy">`:'';
    const why=T[w.uid]?.why?.[w.id];
    const bonus=!w.meal&&T[w.uid]?.weeklyBonus?.[monday(w.day)]===w.id;
    const note=w.meal?'Middag':h(spName(w))+' · '+dur(w.sec)+(w.km>0?' · '+nf(w.km,2)+' km':'');
    return `<article class="cal-card">
      <div class="cal-owner"><span class="initial" style="--person:${col(p).b}">${avatar(p)}</span>
        <div><b>${name(w.uid)}</b><small>${ctx.when(w.day)} ${timeText(w.time)} · ${note}</small></div></div>
      <b>${w.meal?h(w.title||'Middag'):dots(w.sport)+named(w)}</b>
      ${record?`<strong>🏆 ${record}</strong>`:''}
      ${bonus?'<strong>⭐ Ukebonus opptjent</strong>':''}
      ${photo}
      ${w.meal?'':`<small>${h(why || (person(w.uid).fri?.includes(monday(w.day))?'Tellende økt · friuke':'Tellende økt'))}</small>`}
    </article>`;
  }

  function activity() {
    const week=monday(today), counts=new Map();
    for(const w of workouts){
      if(w.day>=week&&w.day<=today&&T[w.uid]?.why?.[w.id]==='') counts.set(w.uid,(counts.get(w.uid)||0)+1);
    }
    const top=Math.max(0,...counts.values());
    const winners=P.filter(p=>counts.get(p.id)===top).map(p=>name(p.id));
    const all=[...workouts,...meals].sort((a,b)=>b.day.localeCompare(a.day)||(+b.created||0)-(+a.created||0));
    return `${top?`<div class="cal-card cal-feature"><b>Ukas mest aktive</b><h3>${winners.join(' · ')}</h3><small>${count(top)} som teller</small></div>`:''}
      <h3>Siste fra gjengen</h3>
      ${all.slice(0,limit).map(item).join('')||'<p>Ingen aktiviteter ennå.</p>'}
      ${all.length>limit?'<button class="alt" data-action="more">Vis flere</button>':''}`;
  }

  function month() {
    const first=day.slice(0,7)+'-01', start=monday(first);
    const length=new Date(dt(day).getFullYear(),dt(day).getMonth()+1,0).getDate();
    const offset=(dt(first).getDay()+6)%7;
    const byDay=new Map(), taken=new Set(), free=new Set();
    const visible=workouts.filter(w=>group||w.uid===me);
    const events=schedule.plans.filter(p=>group||eligible(p,me));
    for (const w of visible) {
      if (!byDay.has(w.day)) byDay.set(w.day,[]);
      byDay.get(w.day).push(w);
    }
    for (const p of events) taken.add(p.day);
    for (const p of P.filter(p=>group||p.id===me)) for (const w of p.fri||[]) free.add(w);
    const monthly=visible.filter(w=>w.day.startsWith(first.slice(0,7)));
    const bonuses=P.filter(p=>group||p.id===me).reduce((n,p)=>n+Object.keys(T[p.id]?.weeklyBonus||{}).filter(key=>key.startsWith(first.slice(0,7))).length,0);
    const pageDays=Array.from({length:length+offset},(_,i)=>plus(start,i));
    const cell=d=>{
      if (d<first) return '<span></span>';
      const rows=byDay.get(d)||[], vacation=free.has(monday(d));
      const kinds=[...new Set(rows.map(w=>w.sport))].slice(0,3);
      return `<button data-action="day" data-key="${d}" aria-pressed="${d===day}" class="${d===today?'now ':''}${vacation?'leave':''}" aria-label="${dateText(d,{day:'numeric',month:'long'})}, ${count(rows.length)}${taken.has(d)?', planlagt':''}${vacation?', friuke':''}">
        ${dt(d).getDate()}<span>${kinds.map(dots).join('')}${taken.has(d)?'<i class="planned-dot"></i>':''}</span>
      </button>`;
    };
    const heat=Array.from({length:182},(_,i)=>plus(monday(today),i-175));
    const types=[...new Set(monthly.map(w=>w.sport))].filter(s=>sports.includes(s));
    return `${segment('scope',[['mine','Mine'],['all','Gruppa']],group?'all':'mine')}
      <section class="cal-card">
        <div class="cal-month"><button data-action="prev" aria-label="Forrige måned">‹</button><h3>${dateText(day,{month:'long',year:'numeric'})}</h3><button data-action="next" aria-label="Neste måned">›</button></div>
        <div class="cal-grid">${['Ma','Ti','On','To','Fr','Lø','Sø'].map(d=>`<b>${d}</b>`).join('')}${pageDays.map(cell).join('')}</div>
        <div class="cal-key">${types.map(sport=>`<span>${dots(sport)}${h(spName({sport}))}</span>`).join('')}<span>○ Plan</span><span>☀ Friuke</span></div>
        <strong>${count(monthly.length)} · ${dur(monthly.reduce((n,w)=>n+w.sec,0))} · ${nf(monthly.reduce((n,w)=>n+(w.km||0),0),1)} km</strong>
        <small>${bonuses} ${bonuses===1?'ukebonus':'ukebonuser'} for uker som starter i måneden</small>
      </section>
      <div class="cal-actions"><h3>${dateText(day,{day:'numeric',month:'long'})}</h3><button data-action="today">I dag</button><button class="alt" data-action="create">+ Planlegg</button></div>
      ${events.filter(p=>p.day===day).map(planCard).join('')}
      ${(byDay.get(day)||[]).map(item).join('')||'<p class="small soft">Ingen økter registrert denne dagen.</p>'}
      <section class="cal-card"><h3>Siste 26 uker</h3>
      <div class="cal-heat" role="img" aria-label="Treningsmengde per dag de siste 26 ukene">${heat.map(d=>`<i title="${d} · ${count(byDay.get(d)?.length||0)}" style="--load:${Math.min(100,(byDay.get(d)?.length||0)*34)}%"></i>`).join('')}</div>
      <small>Mørkere ruter betyr flere økter. Hver kolonne er én uke.</small></section>`;
  }

  function render(){
    if (draft) return;
    const {plans}=schedule;
    const selected=plans.filter(p=>eligible(p,me));
    const upcoming=selected.filter(p=>p.day>=today),past=selected.filter(p=>p.day<today).reverse();
    body.innerHTML=segment('page',[['calendar','Kalender'],['plans','Planer'],['feed','Aktivitet']],page)
      + '<p class="cal-alert" role="alert"></p>'
      + (page==='feed'?activity():page==='plans'?`
        <button class="go" data-action="create">Planlegg økt</button>
        <h3>Mine planer og invitasjoner</h3>
        ${upcoming.map(planCard).join('')||'<p>Du har ingen kommende planer.</p>'}
        ${past.length?'<h3>Tidligere planer</h3>'+past.map(planCard).join(''):''}`:month());
    body.querySelector('.cal-alert').textContent=message;
  }

  function editor(){
    draft=true;
    dialog.scrollTop=0;
    body.innerHTML=`<form class="cal-card"><h3>Planlegg økt</h3>
      <label>Navn på økta<input name="title" required maxlength="80" placeholder="Løpetur i parken"></label>
      <label>Aktivitet<select name="sport">${sports.map(sport=>`<option value="${sport}">${h(spName({sport}))}</option>`).join('')}</select></label>
      <div class="g2"><label>Dato<input name="day" type="date" required value="${day}"></label><label>Klokkeslett<input name="time" type="time" required value="18:00"></label></div>
      <div data-existing></div>
      ${P.length>1?'<h3>Inviter eller tagg</h3>':''}
      ${P.filter(p=>p.id!==me).map(p=>`<label class="invite"><input type="checkbox" name="invite" value="${h(p.id)}">${name(p.id)}</label>`).join('')}
      <small>Hele gruppa kan se planen. Hver deltaker svarer selv og logger sin egen økt. Planer gir ingen poeng.</small>
      <p class="cal-alert" role="alert"></p>
      <button class="go">Lagre plan</button><button type="button" data-action="back">Avbryt</button>
    </form>`;
    const form=body.querySelector('form');
    const existing=()=>{
      const key=form.elements.namedItem('day').value;
      const options=key<=today?ownWorkouts({day:key}):[];
      form.querySelector('[data-existing]').innerHTML=options.length?`<label>Koble til egen økt<select name="workout"><option value="">Ingen økt valgt</option>${options.map(w=>`<option value="${h(w.id)}">${h(w.time)} · ${named(w)}</option>`).join('')}</select></label>`:'';
    };
    form.elements.namedItem('day').onchange=existing;
    existing();
    form.onsubmit=e=>{
      e.preventDefault();
      const data=new FormData(form);
      const title=data.get('title').trim(), date=data.get('day'), time=data.get('time');
      if(!title||!validDay(date)||!timeText(time)){
        form.querySelector('.cal-alert').textContent='Fyll ut navn, dato og klokkeslett.';return;
      }
      const plan={day:date,time,sport:data.get('sport'),title,invited:data.getAll('invite'),created:Date.now()};
      if(data.get('workout')&&linked(plan,me,data.get('workout')))plan.workout=data.get('workout');
      save(async()=>{
        await db.collection('plans/'+me+'/items').doc().set(plan);
        day=date;draft=false;page='plans';
      });
    };
  }

  async function save(write){
    if(busy||!can())return;
    busy=true;message='';body.inert=true;
    try {await write()}
    catch {message='Kunne ikke lagre planen. Sjekk tilkoblingen og prøv igjen.'}
    finally{
      body.inert=false;busy=false;
      if(!draft)render();
      if(message){
        const alert=body.querySelector('.cal-alert');
        alert.textContent=message;alert.scrollIntoView({block:'nearest'});
      }
    }
  }

  function respond(p,status,workout){
    if (!p || !eligible(p,me)) return;
    if (workout&&!linked(p,me,workout))return;
    if (p.uid===me) return save(()=>db.doc(p.path).update({workout:workout||null}));
    const answer={plan:p.path,status,created:Date.now()};
    if(workout&&status==='yes')answer.workout=workout;
    save(()=>db.doc('plans/'+me+'/items/r-'+p.uid+'-'+p.id).set(answer));
  }

  const forNode=node=>schedule.plans.find(p=>p.path===node.closest('[data-plan]')?.dataset.plan);
  dialog.onchange=e=>{
    if(e.target.matches('[data-link]'))respond(forNode(e.target),'yes',e.target.value);
  };
  dialog.onclick=e=>{
    const b=e.target.closest('button[data-action]');
    if (!b||busy) return;
    const {action,key}=b.dataset;
    message='';
    if(action==='close')return dialog.close();
    if(action==='create'){if(can())editor();return}
    if(action==='back')draft=false;
    if(action==='page')page=key;
    if(action==='scope')group=key==='all';
    if(action==='day')day=key;
    if(action==='today')day=today;
    if(action==='prev'||action==='next'){
      const d=dt(day);d.setDate(1);d.setMonth(d.getMonth()+(action==='next'?1:-1));day=iso(d);
    }
    if(action==='more')limit+=20;
    if(action==='yes'||action==='no'){
      const p=forNode(b);
      if(p)respond(p,action,schedule.answers.get(p.path+'/'+me)?.workout);
      return;
    }
    if(action==='cancel'){
      const p=forNode(b);
      if(p&&p.uid===me&&confirm('Slette planen? Registrerte økter blir stående.'))save(()=>db.doc(p.path).delete());
      return;
    }
    render();
    if(action==='day')body.querySelector('.cal-actions')?.scrollIntoView({block:'nearest'});
  };
  const stop=P.map(p=>db.collection('plans/'+p.id+'/items').onSnapshot(s=>{
    planRows[p.id]=s.docs.map(d=>({...d.data(),id:d.id}));
    schedule=calendarPlans(P,planRows);
    if(!busy&&!draft)render();
  }));
  dialog.onclose=()=>{for(const unsubscribe of stop)unsubscribe();dialog.remove()};
  render();dialog.showModal();
}
