import { test } from 'node:test';
import assert from 'node:assert/strict';
import { quiet, notices } from '../club.js';
import { DEF, score } from '../scoring.js';
import { recordLabels } from '../calendar.js';

test('stilletid er lokal, også over midnatt og når funksjonen er av',()=>{
  assert.equal(quiet(22,22,7),true);
  assert.equal(quiet(0,22,7),true);
  assert.equal(quiet(7,22,7),false);
  assert.equal(quiet(12,12,12),false);
  assert.equal(quiet(13,10,14),true);
});

test('varsler bruker tellende økter og skjuler besvarte invitasjoner',()=>{
  const day='2027-01-10',P=[{id:'a',fri:[]},{id:'b',fri:[]}];
  const rows=['2027-01-04','2027-01-05',day].map((day,i)=>({id:String(i),day,time:'13:00',sec:1800,km:i+1,sport:'lop'}));
  const W={a:rows,b:rows.slice(0,2)};
  const plans={b:[{id:'p',invited:['a'],day,time:'18:00',sport:'tur'}]};
  const ctx={P,me:'a',W,plans,cfg:DEF,recordLabels,B:{},plus:()=>day,T:{a:score(DEF,[],rows),b:score(DEF,[],W.b)}};
  assert.deepEqual(notices(ctx,{},day),[]);
  const options={invite:true,group:true,record:true,bonus:true,race:true,sunday:true};
  assert.deepEqual(notices(ctx,options,day),['Invitasjon i kalenderen · 2027-01-10 kl. 18:00','Ny personlig treningsrekord i dag!','Søndagsrapport · 3 av 3 økter denne uka. 4 sesongpoeng.']);
  plans.a=[{id:'r-b-p',plan:'plans/b/items/p',status:'yes'}];
  assert.deepEqual(notices(ctx,{invite:true},day),[]);
  ctx.me='b';
  assert.deepEqual(notices(ctx,{bonus:true,race:true},day),['Fra 1. til 2. plass i dag.','Én tellende økt igjen til ukebonus.']);
  ctx.T.b=ctx.T.a;
  assert.deepEqual(notices(ctx,{group:true},day),['Alle har nådd ukemålet!']);
});
