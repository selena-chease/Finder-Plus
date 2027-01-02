// Keeps the web app itself on the phone, so that it opens at once and can say
// so when the Mac can't be reached. Files and lists of files are never kept.
const CACHE = 'finder-plus-{{version}}';
const SHELL = ['/', '/app.js', '/style.css', '/manifest.webmanifest', '/strings.json', '/app-icon-192.png', '/app-icon-512.png'];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(caches.keys()
    .then(names => Promise.all(names.filter(name => name !== CACHE).map(name => caches.delete(name))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== location.origin || !SHELL.includes(url.pathname)) return;
  event.respondWith(caches.open(CACHE).then(async cache => {
    const kept = await cache.match(url.pathname);
    const fresh = fetch(event.request).then(response => {
      if (response.ok) cache.put(url.pathname, response.clone());
      return response;
    });
    if (!kept) return fresh;
    // The next start has what changed on the Mac.
    event.waitUntil(fresh.catch(() => {}));
    return kept;
  }));
});
