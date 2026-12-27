import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { PGlite } from '@electric-sql/pglite';

test('Kontosletting rydder egne dokumenter og overfører eierskap i samme transaksjon', async t => {
  const sql = readFileSync(new URL('../Server/6-delete-account.sql', import.meta.url), 'utf8');
  const db = new PGlite();
  t.after(() => db.close());
  const owner = '11111111-1111-4111-8111-111111111111';
  const other = '22222222-2222-4222-8222-222222222222';
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role;
    create schema auth;
    create schema storage;
    create schema private;
    create table auth.users(id uuid primary key);
    create table storage.objects(bucket_id text, name text);
    create table private.settings(id int, join_code text);
    create table public.members(user_id uuid references auth.users on delete cascade, joined_at date, is_owner boolean);
    create table public.docs(path text);
    insert into auth.users values ('${owner}'), ('${other}');
    insert into private.settings values (1, 'old');
    insert into public.members values ('${owner}', '2026-12-02', true), ('${other}', '2026-12-04', false);
    insert into public.docs values ('players/${owner}'), ('data/users/${owner}/weight'), ('workouts/${owner}/items/1'),
      ('config/season'), ('players/${other}'), ('meals/${other}/items/${owner}');
    insert into storage.objects values ('photos','${owner}_ok.jpg'), ('photos','${other}_other.jpg'), ('test','${owner}_test.jpg');
  `);
  await db.exec(sql);
  await db.exec('set role authenticated');
  const photos = () => db.query('select * from account_photos($1)', [owner]);
  await assert.rejects(photos(), { code: '42501' });
  await db.exec('set role service_role');
  assert.deepEqual((await photos()).rows, [{ name: owner + '_ok.jpg' }]);
  await db.exec('reset role');
  const remove = () => db.query('delete from auth.users where id=$1', [owner]);
  const owners = async () => (await db.query('select user_id from members where is_owner')).rows;
  await db.exec('begin');
  await remove();
  await db.exec('rollback');
  assert.deepEqual(await owners(), [{ user_id: owner }]);
  await remove();
  assert.deepEqual(await owners(), [{ user_id: other }]);
  assert.deepEqual((await db.query('select path from docs order by path')).rows.map(r => r.path),
    ['config/season', 'meals/' + other + '/items/' + owner, 'players/' + other]);
  assert.ok((await db.query('select join_code from private.settings')).rows[0].join_code !== 'old');
});
