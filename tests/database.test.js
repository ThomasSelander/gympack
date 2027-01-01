import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import test from 'node:test';
import { PGlite } from '@electric-sql/pglite';

const owner = '11111111-1111-4111-8111-111111111111';
const member = '22222222-2222-4222-8222-222222222222';
const outside = '33333333-3333-4333-8333-333333333333';

async function migrate(db) {
  // Minimal Supabase fixtures. Cron receives SQL as text and never executes it.
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role;
    create schema auth;
    grant usage on schema auth to authenticated;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$ select current_setting('request.jwt.claim.sub', true)::uuid $$;
    create schema storage;
    create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
    create table storage.objects (bucket_id text, name text);
    create publication supabase_realtime;
    create schema cron;
    create function cron.schedule(text, text, text) returns int language sql as $$ select 1 $$;
  `);
  const files = readdirSync('supabase').filter(f => /^\d+.*\.sql$/.test(f));
  for (const file of files.sort((a, b) => parseInt(a) - parseInt(b))) {
    const sql = readFileSync('supabase/' + file, 'utf8');
    await db.exec(sql.replace(/^create extension if not exists pg_(cron|net);$/gmi, ''));
  }
}

test('Supabase migrations enforce membership, private data and opt-in health sharing', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  await migrate(db);
  const value = async (sql, ...args) => (await db.query(sql, args)).rows[0].v;
  const asUser = id => db.query("select set_config('request.jwt.claim.sub', $1, false)", [id]);
  const paths = async () => (await db.query('select path from docs order by path')).rows.map(row => row.path);
  const insert = path => db.query("insert into docs(path, data) values ($1, '{}')", [path]);
  const denied = { code: '42501' };

  await db.query('insert into auth.users values ($1), ($2), ($3)', [owner, member, outside]);
  const code = await value('select join_code as v from private.settings');
  await db.exec('set role authenticated');
  await asUser(owner);
  assert.equal(await value('select join_group($1) as v', code), true);
  assert.equal(await value('select is_owner() as v'), true);
  const shared = `workouts/${owner}/items/run`;
  const personal = `data/users/${owner}/weight`;
  await insert(shared);
  await insert(personal);
  await db.query('select health_share(false)');
  await db.query("select health_manual((now() at time zone 'Europe/Oslo')::date, 1234, null)");
  const all = await paths();
  assert.equal(all.length, 3);
  assert.equal(all[0], personal);
  assert.ok(all[1].startsWith(`health/${owner}/items/`));

  await asUser(outside);
  assert.deepEqual(await paths(), []);
  await assert.rejects(insert(`players/${outside}`), denied);
  await asUser(member);
  assert.equal(await value('select join_group($1) as v', code), true);
  assert.equal(await value('select invite_code() as v'), null);
  assert.deepEqual(await paths(), [shared]);
  await assert.rejects(insert(`workouts/${owner}/items/other`), denied);
  await assert.rejects(insert(`health/${member}/items/today`), denied);
  await assert.rejects(db.query("select health_srv('due')"), denied);
  await assert.rejects(db.query('select remind_settings()'), denied);
  assert.equal(await value('select remove_member($1) as v', owner), false);

  await asUser(owner);
  await db.query('select health_share(true)');
  await asUser(member);
  assert.deepEqual(await paths(), [all[1], shared]);
  await asUser(owner);
  await db.query('select health_share(false)');
  await asUser(member);
  assert.deepEqual(await paths(), [shared]);
  await asUser(owner);
  assert.equal(await value('select remove_member($1) as v', member), true);
  assert.ok(await value('select invite_code() as v') !== code);
  await asUser(member);
  assert.deepEqual(await paths(), []);
});

test('Gruppeplaner, påmelding og arkiv respekterer medlemskap og eierskap', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  await migrate(db);
  await db.query('insert into auth.users values ($1), ($2), ($3)', [owner,member,outside]);
  await db.query('insert into members(user_id) values ($1), ($2)', [owner,member]);
  const as = id => db.query("select set_config('request.jwt.claim.sub', $1, false)",[id]);
  const write = (path,data={}) => db.query('insert into docs(path,data) values($1,$2) on conflict(path) do update set data=excluded.data',[path,JSON.stringify(data)]);
  const read = async path => (await db.query('select data from docs where path=$1',[path])).rows[0]?.data;
  await db.exec('set role authenticated');
  await as(owner);
  const plan = 'plans/'+owner+'/items/run';
  await write(plan,{invited:[member]});
  await write('contests/'+owner+'/items/cup');
  await write('config/season',{start:'2020-01-01',end:'2020-02-01',goal:25,extra:true});
  await write('config/season',{start:'2020-03-01',end:'2020-04-01'});
  const archive = 'seasons/2020-01-01';
  assert.deepEqual(await read(archive),{start:'2020-01-01',end:'2020-02-01',goal:25});
  await assert.rejects(write(archive),{code:'42501'});
  await as(member);
  assert.deepEqual(await read(plan),{invited:[member]});
  for (const key of ['plans','contests','entries']) {
    await assert.rejects(write(key+'/'+owner+'/items/other'),{code:'42501'});
    await write(key+'/'+member+'/items/own');
  }
  await assert.rejects(write(plan),{code:'42501'});
  const event = 'contests/'+owner+'/items/cup';
  const signup = 'entries/'+member+'/items/'+owner+'-cup';
  const response = 'plans/'+member+'/items/r-'+owner+'-run';
  await write(signup,{contest:event,team:'A'});
  await write(response,{plan,status:'yes'});
  await as(owner);
  await db.query('delete from docs where path in ($1,$2)', [plan,event]);
  assert.equal(await read(signup),undefined);
  assert.equal(await read(response),undefined);
  await write(plan,{invited:[member]});
  await as(outside);
  assert.equal(await read(plan),undefined);
  await assert.rejects(write('plans/'+outside+'/items/new'),{code:'42501'});
  await db.exec('reset role');
  await db.query('delete from members where user_id=$1',[member]);
  assert.deepEqual(await read(plan),{invited:[]});
  assert.equal(await read('entries/'+member+'/items/own'),undefined);
});

test('Garmin details require consent, stay private when sharing and disappear on withdrawal', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  await migrate(db);
  const value = async (sql, ...args) => (await db.query(sql, args)).rows[0].v;
  const asUser = id => db.query("select set_config('request.jwt.claim.sub', $1, false)", [id]);
  const sync = () => value('select garmin_private($1, $2) as v', owner, {
    '2027-01-05': { restHR: 51 }, g13: { avgHR: 139 }, g14: { avgHR: 156 },
  });
  const saved = () => value("select count(*)::int as v from docs where path like 'data/users/%/garmin-%'");
  await db.query('insert into auth.users values ($1), ($2)', [owner, member]);
  await db.query('insert into members(user_id) values ($1), ($2)', [owner, member]);
  await db.query('insert into private.health(user_id, garmin_secret, auto, share) values ($1, $1, true, true)', [owner]);
  const workout = `workouts/${owner}/items/g13`;
  await db.query("insert into docs(path, data) values ($1, '{\"src\":\"garmin\"}')", [workout]);
  await db.exec('set role service_role');
  assert.equal(await sync(), false);
  await db.exec('set role authenticated');
  await asUser(owner);
  assert.equal(await saved(), 0);
  assert.equal(await value('select health_insights(true) as v'), true);
  await assert.rejects(sync(), { code: '42501' });
  await db.exec('set role service_role');
  assert.equal(await value('select garmin_private($1) as v', owner), true);
  assert.equal(await sync(), true);
  await db.exec('set role authenticated');
  await asUser(member);
  assert.equal(await saved(), 0);
  assert.equal(await value('select data as v from docs where path = $1', workout).then(row => row.avgHR), undefined);
  await asUser(owner);
  assert.equal(await saved(), 2);
  await db.query('delete from docs where path = $1', [workout]);
  assert.equal(await saved(), 1);
  assert.equal(await value('select health_insights(false) as v'), true);
  assert.equal(await saved(), 0);
  await db.exec('set role service_role');
  assert.equal(await sync(), false);
  await db.exec('reset role');
  await db.query('update private.health set insights = true where user_id = $1', [owner]);
  assert.equal(await sync(), true);
  assert.equal(await saved(), 1);
  await db.query('update private.health set garmin_secret = null where user_id = $1', [owner]);
  assert.equal(await saved(), 0);
});
