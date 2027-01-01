import test from 'node:test';
import assert from 'node:assert/strict';
import { calendarPlans, recordLabels } from '../calendar.js';

test('rekorder følger tidspunkt, person og type, med én tidligere økt som grunnlag', () => {
  const run = (id, time, km, sec = 1200) => ({ id, day: '2027-01-01', sport: 'lop', time, km, sec });
  const rows = [
    run('late', '17:00', 7),
    run('first', '09:00', 5),
    run('tie', '10:00', 5),
    run('nodistance', '11:00', 0),
    run('duration', '12:00', 0, 2000),
    { ...run('other', '18:00', 30), sport: 'sykkel' },
    { ...run('a', '19:00', 0), sport: 'annet', own: 'Dans' },
    { ...run('b', '20:00', 0, 5000), sport: 'annet', own: 'Padel' },
  ];
  assert.deepEqual([...recordLabels({ ada: rows, bob: [run('x','22:00', 42)] })], [
    ['ada/duration','Ny rekord · lengste varighet'],
    ['ada/late','Ny rekord · lengste distanse'],
  ]);
  assert.equal(rows[0].id, 'late');
});

test('kalenderen validerer dato og svar, avsenderen følger dokumentstien', () => {
  const players = ['ada','bob','tina'].map(id=>({ id }));
  const plan = {
    id: 'run', uid: 'bob', day: '2028-02-29', time: '12:00', sport: 'lop', title: 'Intervall',
    invited: ['bob','ada','bob','former-member'],
  };
  const reply = { id: 'r-ada-run', plan: 'plans/ada/items/run', status: 'yes', uid: 'ada' };
  const { plans, answers } = calendarPlans(players, {
    ada: [plan, {...plan, id:'bad1', day:'2027-02-29'}, {...plan, id:'bad2', time:'24:00'}],
    bob: [reply, {...reply, id:'fake', status:'no'}, {...reply, status:'maybe'}],
    tina: [reply],
  });
  assert.equal(plans.length, 1);
  assert.equal(plans[0].uid, 'ada');
  assert.deepEqual(plans[0].invited, ['bob']);
  assert.deepEqual([...answers], [['plans/ada/items/run/bob',reply]]);
  assert.equal(calendarPlans(players, { bob: [reply] }).answers.size, 0);
});
