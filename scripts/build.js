import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { dirname } from 'node:path';
import { gzipSync } from 'node:zlib';

const files = [
  '.nojekyll', 'index.html', 'manifest.webmanifest', 'config.js', 'supabase.js', 'backend.js', 'scoring.js', 'highlights.js', 'calendar.js', 'calendar.css', 'club.js', 'club.css', 'rivals.js', 'rivals.css', 'sw.js',
  'ios/GymPack/Assets.xcassets/LaunchRocket.imageset/launch.svg',
  'icon-180.png', 'icon-192.png', 'icon-512.png', 'icon-maskable-512.png',
];
const html = readFileSync('index.html', 'utf8');
const manifest = JSON.parse(readFileSync('manifest.webmanifest', 'utf8'));
assert.equal(manifest.start_url, './');
assert.equal(manifest.scope, './');
for (const { src, sizes } of manifest.icons) {
  const file = src.split('?')[0];
  assert(files.includes(file), file);
  const png = readFileSync(file);
  assert.equal(png.toString('ascii', 1, 4), 'PNG');
  assert.equal(sizes, png.readUInt32BE(16) + 'x' + png.readUInt32BE(20), file);
}
for (const [, src] of html.matchAll(/<(?:script|link|img)\b[^>]*?\b(?:src|href)="([^"?]+)(?:\?[^"]*)?"/g)) {
  if (!src.startsWith('https://')) assert(files.includes(src), 'Missing asset: ' + src);
}

const bytes = files.filter(f => !f.endsWith('.png')).reduce((sum, f) => sum + gzipSync(readFileSync(f)).length, 0);
console.log('HTML, CSS, SVG, JS and manifest (gzip):', bytes, 'bytes');
assert(bytes <= 160 * 1024, 'Exceeded 160 KiB compressed text budget');

rmSync('dist', { recursive: true, force: true });
for (const file of files) {
  const target = 'dist/' + file;
  mkdirSync(dirname(target), { recursive: true });
  copyFileSync(file, target);
}
