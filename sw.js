const CACHE_NAME = 'drink-pos-pwa-v24-29';
const ASSETS_TO_CACHE = ['./', './index.html', './manifest.json', './icon.svg', './material-symbols.woff2'];
self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE_NAME).then((cache) => cache.addAll(ASSETS_TO_CACHE)));
  self.skipWaiting();
});
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter((key) => key !== CACHE_NAME).map((key) => caches.delete(key)));
    await self.clients.claim();
    const clients = await self.clients.matchAll({ type: 'window' });
    for (const client of clients) client.postMessage({ type: 'POS_SW_ACTIVATED', cache: CACHE_NAME });
  })());
});
self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  try {
    const reqUrl = new URL(event.request.url);
    if (reqUrl.pathname.includes('/api/') || reqUrl.pathname.endsWith('bridge_config.json')) return;
  } catch (_) {}
  const isDocument = event.request.mode === 'navigate' || new URL(event.request.url).pathname.endsWith('/index.html');
  event.respondWith(
    fetch(event.request, isDocument ? { cache: 'no-store' } : undefined)
      .then((response) => {
        if (response && response.status === 200 && response.type === 'basic') {
          const cloned = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(event.request, cloned));
        }
        return response;
      })
      .catch(() => caches.match(event.request).then((cached) => cached || caches.match('./index.html')))
  );
});
