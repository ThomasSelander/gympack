// Bare offentlige appfiler. API-svar og brukerbilder går aldri i dette lageret.
const cacheName = 'gympack-web-v1';
const files = ['./', 'index.html', 'ios/GymPack/Assets.xcassets/LaunchRocket.imageset/launch.svg', 'config.js', 'backend.js', 'scoring.js', 'highlights.js', 'calendar.js', 'calendar.css', 'club.js', 'club.css', 'rivals.js', 'rivals.css', 'supabase.js']
  .map(path => new URL(path, self.registration.scope).href);
self.addEventListener('install', e => e.waitUntil((async () => {
  const cache = await caches.open(cacheName);
  await cache.addAll(files);
  await self.skipWaiting();
})()));
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const request = e.request;
  if (request.method !== 'GET' || !files.includes(request.url)) return;
  e.respondWith((async () => {
    const cache = await caches.open(cacheName);
    try {
      const response = await fetch(request);
      if (response.ok && !response.redirected) await cache.put(request, response.clone()).catch(() => {});
      return response;
    } catch {
      return await cache.match(request) || Response.error();
    }
  })());
});
self.addEventListener('push', e => { let d = {}; try { d = e.data.json() } catch {} e.waitUntil(self.registration.showNotification(d.title || 'GymPack', { body: d.body || '', icon: 'icon-192.png?v=2', tag: 'paminnelse' })) });
self.addEventListener('notificationclick', e => { e.notification.close(); e.waitUntil(self.clients.matchAll({ type: 'window' }).then(c => c[0] ? c[0].focus() : self.clients.openWindow('./'))) });
