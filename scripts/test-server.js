import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { extname } from 'node:path';

const types = { '.css': 'text/css', '.html': 'text/html', '.js': 'text/javascript', '.png': 'image/png', '.svg': 'image/svg+xml', '.webmanifest': 'application/manifest+json' };

createServer(async (req, res) => {
  const path = new URL(req.url, 'http://localhost').pathname;
  const file = path === '/' ? 'index.html' : path.slice(1);
  const type = types[extname(file)];
  // Også tjenestearbeideren skal bare få lokal testkonfigurasjon.
  if (file === 'config.js') {
    return res.writeHead(200, { 'Content-Type': types['.js'] })
      .end('window.BR = { url: location.origin, key: "local-test" };');
  }
  if (!type || (file.includes('/') && file !== 'ios/GymPack/Assets.xcassets/LaunchRocket.imageset/launch.svg')) return res.writeHead(404).end();
  try {
    const data = await readFile('dist/' + file);
    res.writeHead(200, { 'Content-Type': type }).end(data);
  } catch {
    res.writeHead(404).end();
  }
}).listen(4173, '127.0.0.1');
