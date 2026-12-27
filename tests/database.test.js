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
