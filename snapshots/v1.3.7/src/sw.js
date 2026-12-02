// Service worker: свежий HTML из сети, кеш — только для офлайна.
// При релизе поднимай версию CACHE, чтобы удалить старый кеш.
const CACHE = 'conv-v11';
const INDEX = 'index.html';
const FILES = [INDEX, 'ico.png', 'ico-192.png', 'ico-maskable-512.png', 'manifest.json'];

self.addEventListener('install', (e) => {
  e.waitUntil(
    caches.open(CACHE)
      .then((c) => c.addAll(FILES))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(
        keys.filter((k) => k !== CACHE && k.indexOf('conv-v') === 0)
          .map((k) => caches.delete(k))
      ))
      .then(() => self.clients.claim())
  );
});

function cachePut(key, res) {
  if (!res || !res.ok) return;
  const copy = res.clone();
  caches.open(CACHE)
    .then((c) => c.put(key, copy))
    .catch(() => {});
}

function offlinePage() {
  return new Response(
    '<!DOCTYPE html><html lang="ru"><meta charset="utf-8"><title>Нет сети</title>' +
    '<body style="font-family:sans-serif;padding:24px;text-align:center">' +
    '<h1>Нет сети</h1><p>Откройте приложение один раз с интернетом.</p></body></html>',
    { status: 503, headers: { 'Content-Type': 'text/html; charset=utf-8' } }
  );
}

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;

  let url;
  try { url = new URL(req.url); } catch (err) { return; }
  // Курсы с внешних API и прочие сторонние запросы не трогаем.
  if (url.origin !== self.location.origin) return;

  if (req.mode === 'navigate') {
    e.respondWith(
      fetch(req, { cache: 'no-cache' })
        .then((res) => {
          if (!res || !res.ok) throw new Error('HTTP ' + (res ? res.status : '?'));
          cachePut(INDEX, res);
          return res;
        })
        .catch(() => caches.match(INDEX).then((r) => r || offlinePage()))
    );
    return;
  }

  e.respondWith(
    caches.match(req).then((cached) => {
      const network = fetch(req, { cache: 'no-cache' })
        .then((res) => { cachePut(req, res); return res; })
        .catch(() => cached || offlinePage());
      return cached || network;
    })
  );
});
