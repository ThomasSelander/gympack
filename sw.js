self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('push', e => { let d = {}; try { d = e.data.json() } catch {} e.waitUntil(self.registration.showNotification(d.title || 'GymPack', { body: d.body || '', icon: 'icon-192.png?v=2', tag: 'paminnelse' })) });
self.addEventListener('notificationclick', e => { e.notification.close(); e.waitUntil(self.clients.matchAll({ type: 'window' }).then(c => c[0] ? c[0].focus() : self.clients.openWindow('./'))) });
