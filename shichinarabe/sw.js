const CACHE_PREFIX = 'shichinarabe-';
const CACHE_VERSION = 'v1';
const CACHE_NAME = CACHE_PREFIX + CACHE_VERSION;
const PRECACHE_URLS = [
  './',
  './index.html',
  './style.css?v=1',
  './app.js?v=1',
  './manifest.json',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './icons/apple-touch-icon.png'
];

self.addEventListener('install', (e) => {
  e.waitUntil(
    caches.open(CACHE_NAME)
      .then((c) => c.addAll(PRECACHE_URLS))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((ks) => Promise.all(
        ks.filter((k) => k.startsWith(CACHE_PREFIX) && k !== CACHE_NAME).map((k) => caches.delete(k))
      ))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('message', (e) => {
  if (e.data && e.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
});

self.addEventListener('fetch', (e) => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  if (u.origin !== self.location.origin || !u.pathname.startsWith(new URL(self.registration.scope).pathname)) {
    return;
  }
  if (r.mode === 'navigate') {
    e.respondWith(
      fetch(r)
        .then((x) => {
          if (x && x.ok) {
            const copy = x.clone();
            caches.open(CACHE_NAME).then((c) => c.put('./index.html', copy));
          }
          return x;
        })
        .catch(() => caches.match('./index.html').then((m) => m || caches.match('./')))
    );
    return;
  }
  e.respondWith(
    caches.match(r).then((hit) => {
      const net = fetch(r)
        .then((x) => {
          if (x && x.ok && x.type === 'basic') {
            const copy = x.clone();
            caches.open(CACHE_NAME).then((c) => c.put(r, copy));
          }
          return x;
        })
        .catch(() => hit);
      return hit || net;
    })
  );
});
