import { events, iso, monday, okDay, score, sideValue } from './scoring.js';
import { calendarPlans } from './calendar.js';

function sheet(title) {
  const dialog = document.createElement('dialog');
  dialog.className = 'club';
  dialog.setAttribute('aria-label',title);
  dialog.innerHTML = `<div class="dh"><h2>${title}</h2><button data-act="close">Ferdig</button></div><div class="df"></div>`;
  document.body.append(dialog);
  dialog.addEventListener('close',()=>{
    const toast=dialog.querySelector('#toast');
    if(toast) document.body.append(toast);
    dialog.remove();
  });
  return dialog;
}

export function openClub(ctx, showHistory) {
  const { P,me,cfg,W,B,HS,hst,contests,entries,db,h,nf,plus,can,history } = ctx;
  const dialog=sheet('Konkurranser'), body=dialog.querySelector('.df');
  const today=iso(new Date());
  let busy=false, kind='steps';
  const label=(n,unit)=>n==null?'Ingen delte tall':nf(n,unit==='km'?2:0)+' '+unit;
  const competition = (c,i) => {
    const [title,unit,goal]=events[c.kind], team=c.kind==='team', ended=c.end<today;
    const results=[];
    for (const p of P) {
      const entry=entries[p.id]?.find(e=>e.contest===c.path);
      if (!entry || (team&&!['A','B'].includes(entry.team))) continue;
      const health=p.id===me&&!hst?.share?[]:HS[p.id]||[];
      results.push({p,entry,n:sideValue(c,cfg,W[p.id]||[],health,today)});
    }
    results.sort((a,b)=>(b.n??-1)-(a.n??-1));
    const total=rows=>rows.reduce((sum,r)=>sum+r.n,0);
    const joined=results.some(r=>r.p.id===me);
    const button=(value,title)=>`<button class="alt" data-enter="${i}" data-team="${value}">${title}</button>`;
    const teams=['A','B'].map(id=>results.filter(r=>r.entry.team===id));
    const standings=team?teams.map((rows,j)=>`<div class="club-row"><b>Lag ${j?'B':'A'} · ${rows.length}</b>${label(total(rows),unit)}</div>`).join('')+
      (teams.some(rows=>rows.length<2)?'<small>Minst to på hvert lag for en gyldig kamp.</small>':''):
      c.kind==='earth'?`<b>Felles mål · ${label(total(results),unit)} av 40 075 km</b>`:'';
    return `<section><h3>${title}${ended?' · avsluttet':''}</h3><small>${h(c.start)} – ${h(c.end)} · ${h(c.host.name)}</small>
      ${standings}
      ${results.map(({p,n,entry})=>`<div class="club-row"><span>${team?'Lag '+entry.team+' · ':''}${h(p.name)}</span><b>${label(n,unit)}${goal && c.kind==='climb' && n>=goal?' · I mål':''}</b></div>`).join('')||'<p>Ingen påmeldte ennå.</p>'}
      ${c.kind==='steps'&&!hst?.share?'<small>For å delta må du dele skritt med gruppa i helseinnstillingene.</small>':''}
      ${joined?button('leave','Meld meg av'):ended||(c.kind==='steps'&&!hst?.share)?'':team?button('A','Bli med på lag A')+button('B','Bli med på lag B'):button('','Bli med')}
      ${c.host.id===me?`<button data-remove="${i}">Slett konkurranse</button>`:''}</section>`;
  };
  function archive(s,i) {
    const list=P.map(p=>({p,t:score(s,p.fri.filter(d=>d>=monday(s.start)&&d<=s.end),W[p.id],B[p.id])}))
      .filter(r=>r.t.n>0).sort((a,b)=>b.t.n-a.t.n);
    const best=Math.max(0,...list.map(r=>r.t.km));
    return `<section><b>${h(s.start)} – ${h(s.end)}</b>${list.map(({p,t})=>{
      const rank=list.findIndex(x=>x.t.n===t.n)+1;
      return rank>3?'':`<div class="club-row">${rank}. ${h(p.name)}<b>${t.n} poeng</b></div>`;
    }).join('')||'<p>Ingen delte resultater.</p>'}
    ${best?`<small>Lengst distanse · ${list.filter(r=>r.t.km===best).map(r=>h(r.p.name)).join(', ')} · ${label(best,'km')}</small>`:''}
    <button class="alt" data-past="${i}">Se sesongen</button></section>`;
  }
  let list;
  function render() {
    list=P.flatMap(host=>(contests[host.id]||[]).filter(c=>Object.hasOwn(events,c.kind)&&typeof c.kind==='string'&&okDay(c.start)&&okDay(c.end)&&c.start<=c.end)
      .map(c=>({...c,host,path:`contests/${host.id}/items/${c.id}`}))).sort((a,b)=>b.created-a.created);
    body.innerHTML=`<p class="soft">Delta når du vil. Resultatene gir ingen ekstra sesongpoeng.</p>
      <details><summary>Ny konkurranse</summary>
      <label>Konkurranse<select id="club-kind">${Object.entries(events).map(([key,[title]])=>`<option value="${key}" ${kind===key?'selected':''}>${title}</option>`).join('')}</select></label>
      <label>Varighet<select id="club-duration">${[7,30,90,365].map(n=>`<option value="${n}">${n} dager</option>`).join('')}</select></label>
      <p id="club-rules"></p><button class="go" data-create>Opprett konkurranse</button></details>
      <p role="alert"></p>${list.map(competition).join('')||'<p>Ingen konkurranser ennå.</p>'}
      <h3>Sesonghistorikk</h3><small>Basert på resultatene som fortsatt er delt.</small>
      ${history.map(archive).join('')||'<p>Avsluttede sesonger vises her når neste sesong starter.</p>'}`;
    const select=body.querySelector('#club-kind');
    select.onchange=()=>{
      kind=select.value;
      body.querySelector('#club-duration').value=String(({stable:30,climb:90,earth:365})[kind]||7);
      body.querySelector('#club-rules').textContent=rules[kind]+' Starter i dag. Alle melder seg på selv.';
    };
    select.onchange();
  }
  body.onclick=async e=>{
    const button=e.target.closest('button');
    if(!button||busy)return;
    const d=button.dataset;
    if('past' in d){dialog.close();showHistory(history[d.past]);return}
    if(!can())return;
    busy=true;
    try {
      if('create' in d){
        const n=+body.querySelector('#club-duration').value;
        const {minMin,maxDay,maxWeek,need}=cfg;
        await db.collection('contests/'+me+'/items').doc().set({kind,start:today,end:plus(today,n-1),created:Date.now(),minMin,maxDay,maxWeek,need});
      } else if('remove' in d) {
        const c=list[d.remove];
        if(c.host.id!==me||!confirm('Slette konkurransen for alle? Øktene blir stående.'))return;
        await db.doc(c.path).delete();
      } else if('enter' in d){
        const c=list[d.enter];
        const doc=db.doc(`entries/${me}/items/${c.host.id}-${c.id}`);
        if(d.team==='leave')await doc.delete();
        else await doc.set({contest:c.path,team:d.team});
      }
      render();
    } catch {body.querySelector('[role=alert]').textContent='Kunne ikke lagre. Prøv igjen.'}
    finally {busy=false}
  };
  render();dialog.showModal();
}

const rules={
  steps:'Flest delte skritt.',km:'Flest kilometer fra registrerte økter.',stable:'Flest kalenderuker med nådd øktmål.',
  climb:'Nå 8 849 høydemeter.',team:'Minst to per lag. Flest tellende økter vinner.',earth:'Samle 40 075 km sammen.'
};

const categories={
  invite:'Invitasjoner til fellesøkter',race:'Endret plassering',bonus:'Én økt til ukebonus',
  record:'Personlig rekord',group:'Alle har nådd ukemålet',sunday:'Søndagsrapport'
};
const key=me=>'gp-alerts-'+me;
function preferences(me){
  try{return {from:22,to:7,...JSON.parse(localStorage.getItem(key(me))||'{}')}}
  catch{return {from:22,to:7}}
}
export function quiet(hour,from,to){
  return from<=to?hour>=from&&hour<to:hour>=from||hour<to;
}

export function notices(ctx,options,today){
  const {T,P,W,B,cfg,plans,me,recordLabels}=ctx;
  const week=monday(today), result=[], own=T[me];
  if(!own)return result;
  if(options.invite){
    const calendar=calendarPlans(P,plans);
    for(const p of calendar.plans)if(p.day>=today&&p.invited.includes(me)&&!calendar.answers.has(p.path+'/'+me)){
      result.push('Invitasjon i kalenderen · '+p.day+' kl. '+p.time);
    }
  }
  if(today<cfg.start||today>cfg.end)return result;
  const sessions=own.wk[week]||0;
  if(options.race){
    const before=P.map(p=>score(cfg,p.fri.filter(d=>d<today),(W[p.id]||[]).filter(w=>w.day<today),(B[p.id]||[]).filter(m=>m.day<today)).n);
    const prev=before[P.findIndex(p=>p.id===me)];
    const rank=1+P.filter(p=>T[p.id].n>own.n).length;
    const prior=1+before.filter(n=>n>prev).length;
    if(rank!==prior)result.push(`Fra ${prior}. til ${rank}. plass i dag.`);
  }
  if(options.bonus&&sessions===cfg.need-1&&!own.free.includes(week)&&cfg.need<=cfg.maxWeek)result.push('Én tellende økt igjen til ukebonus.');
  if(options.record){
    const labels=recordLabels({[me]:W[me]||[]});
    if((W[me]||[]).some(w=>w.day===today&&labels.has(me+'/'+w.id)))result.push('Ny personlig treningsrekord i dag!');
  }
  if(options.group&&P.length>1&&P.every(p=>T[p.id].wk[week]>=cfg.need))result.push('Alle har nådd ukemålet!');
  if(options.sunday&&ctx.plus(week,6)===today)result.push(`Søndagsrapport · ${sessions} av ${cfg.need} økter denne uka. ${own.n} sesongpoeng.`);
  return result;
}

export function checkAlerts(ctx){
  const opts=preferences(ctx.me),now=new Date(),container=document.getElementById('smart-notices');
  const active=Object.keys(categories).some(k=>opts[k])&&!quiet(now.getHours(),opts.from,opts.to);
  const text=active?notices(ctx,opts,iso(now)).join('\n'):'';
  if(container.textContent!==text)container.textContent=text;
  container.hidden=!text;
}

export function openAlerts(ctx){
  const dialog=sheet('Smarte varsler'),body=dialog.querySelector('.df'),opts=preferences(ctx.me);
  const hours=(name,title)=>`<label>${title}<select name="${name}">${Array.from({length:24},(_,i)=>`<option value="${i}" ${opts[name]===i?'selected':''}>${i.toString().padStart(2,'0')}:00</option>`).join('')}</select></label>`;
  body.innerHTML=`<p>Velg hva du vil se på forsiden når appen er åpen på denne enheten.</p>
    ${Object.entries(categories).map(([k,title])=>`<label class="club-row">${title}<input type="checkbox" name="${k}" ${opts[k]?'checked':''}></label>`).join('')}
    <h3>Stilletid</h3><div class="g2">${hours('from','Fra')}${hours('to','Til')}</div>
    <small>Velg samme klokkeslett for å slå av stilletid.</small><p role="alert"></p>`;
  body.onchange=({target})=>{
    opts[target.name]=target.type==='checkbox'?target.checked:+target.value;
    try{localStorage.setItem(key(ctx.me),JSON.stringify(opts));checkAlerts(ctx)}
    catch{body.querySelector('[role=alert]').textContent='Nettleseren tillater ikke lokal lagring.'}
  };
  dialog.showModal();
}
