import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../', import.meta.url);
const read = file => readFileSync(new URL(file, root), 'utf8');
const config = read('config.js');

test('Klienten bruker en publiserbar Supabase-nøkkel og inneholder ingen kjente servernøkler', () => {
  // Unngå å skrive kildekode eller nøkkelverdier til testloggen ved feil.
  assert.ok(/\bkey\s*:\s*['"]sb_publishable_[\w-]+['"]/.test(config), 'Sjekk nøkkeltypen i config.js');
  for (const file of readdirSync(root).filter(name => /\.(?:js|html|webmanifest)$/.test(name))) {
    const source = read(file);
    assert.ok(!/sb_secret_[\w-]{12,}|-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----/.test(source), file);
    for (const [, payload] of source.matchAll(/eyJ[\w-]+\.(eyJ[\w-]+)\.[\w-]+/g)) {
      const claims = Buffer.from(payload, 'base64url').toString();
      assert.ok(!/"role"\s*:\s*"service_role"/.test(claims), file);
    }
  }
});

test('Planlagte jobber sender cron-hemmeligheten til riktig Supabase-prosjekt', () => {
  const origin = config.match(/\burl\s*:\s*['"](https:\/\/[a-z0-9-]+\.supabase\.co)['"]/i)?.[1];
  assert.ok(origin, 'Sjekk prosjektadressen i config.js');
  const destinations = new Set();
  for (const file of readdirSync(new URL('supabase/', root)).filter(name => name.endsWith('.sql'))) {
    const sql = read('supabase/' + file);
    for (const call of sql.split(/net\.http_post\s*\(/i).slice(1)) {
      const url = call.match(/^\s*url\s*:=\s*'([^']+)'\s*,/i)?.[1];
      assert.ok(url === origin + '/functions/v1/remind' || url === origin + '/functions/v1/health', file);
      destinations.add(url);
    }
  }
  assert.equal(destinations.size, 2);
});
