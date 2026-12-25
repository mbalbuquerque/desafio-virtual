const CACHE = 'cpv-2027-offline-v1';
const OFFLINE = new URL('offline.html', self.registration.scope).href;
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.add(OFFLINE))));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k.startsWith('cpv-2027-offline-') && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('message', e => { if(e.data === 'ACTIVATE_UPDATE') self.skipWaiting(); });
self.addEventListener('fetch', e => {
 const r=e.request;
 if(r.method !== 'GET' || r.mode !== 'navigate' || !r.url.startsWith(self.registration.scope)) return;
 e.respondWith(fetch(r,{cache:'no-store'}).catch(async()=> (await caches.open(CACHE)).match(OFFLINE).then(x=>x || new Response('Sem conexão',{status:503,headers:{'Content-Type':'text/plain;charset=utf-8'}}))));
});
