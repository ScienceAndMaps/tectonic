// Service worker for Global Tectonic Activity: makes the site installable as an app, and caches sensibly.
//  - the site's own files: network first, always checked with the server (so updates arrive), falling back to the
//    last copy when offline
//  - code libraries and fonts (unpkg, Google Fonts): cache first
//  - basemap and terrain tiles (Esri, AWS Terrain Tiles) and plate boundaries: cache first, capped in size
//  - live data (USGS earthquakes, ash advisories): always from the network
// Bump VERSION when the list of app files changes.
const VERSION = 'v12';   // v12: site files always checked with the server (no-cache); v11: offline share-page redirect; v10: maskable icon lifted a little (dy -6); v7: icons (contoured volcano), app name "Tectonic 3D"
const APP = `tectonic-app-${VERSION}`, LIBS = 'tectonic-libs', TILES = 'tectonic-tiles';
const APP_FILES = ['./', 'index.html', 'volcano3d.html', 'data/volcanoes.js', 'manifest.webmanifest',
  'icons/icon-192.png', 'icons/icon-512.png'];
const LIB_HOSTS = ['unpkg.com', 'fonts.googleapis.com', 'fonts.gstatic.com'];
const TILE_HOSTS = ['server.arcgisonline.com', 's3.amazonaws.com', 'raw.githubusercontent.com'];
const MAX_TILES = 2000;

self.addEventListener('install', e => {
  e.waitUntil(caches.open(APP).then(c => Promise.allSettled(APP_FILES.map(f => c.add(new Request(f, { cache: 'reload' }))))));
  self.skipWaiting();
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k.startsWith('tectonic-app-') && k !== APP).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

async function trim(cacheName, max) {
  const c = await caches.open(cacheName), keys = await c.keys();
  for (let i = 0; i < keys.length - max; i++) await c.delete(keys[i]);   // oldest first
}

async function networkFirst(req) {
  const c = await caches.open(APP);
  try {
    // no-cache: always ask the server (a quick "not modified" when nothing changed), rather than taking the
    // browser's own copy, which GitHub Pages lets it keep for up to 10 minutes; so opening the app gets the latest
    const res = await fetch(req, { cache: 'no-cache' });
    if (res.ok) c.put(req, res.clone());
    return res;
  } catch (err) {
    // offline, a shared link's page (v/<name>, v/3d/<name>): go straight to the map it would have opened
    const share = req.mode === 'navigate' && new URL(req.url).pathname.match(/\/v\/(3d\/)?([^/]+?)(?:\.html)?$/);
    if (share) return Response.redirect(`${self.registration.scope}?v=${share[2]}${share[1] ? '&3d=1' : ''}`, 302);
    // offline: the cached copy, ignoring ?v=… so shared links still open the app
    const hit = await c.match(req, { ignoreSearch: true })
      || (req.mode === 'navigate' && await c.match(new URL(req.url).pathname.endsWith('volcano3d.html') ? 'volcano3d.html' : 'index.html'));
    if (hit) return hit;
    throw err;
  }
}

async function cacheFirst(req, cacheName, { allowOpaque = false, max = 0 } = {}) {
  const c = await caches.open(cacheName), hit = await c.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.ok || (allowOpaque && res.type === 'opaque')) {
    await c.put(req, res.clone());
    if (max && Math.random() < 0.05) trim(cacheName, max);   // trim now and then, not on every tile
  }
  return res;
}

self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin === self.location.origin) { e.respondWith(networkFirst(req)); return; }
  if (LIB_HOSTS.includes(url.hostname)) { e.respondWith(cacheFirst(req, LIBS, { allowOpaque: true })); return; }
  if (TILE_HOSTS.includes(url.hostname)) {
    // only the terrain tiles on S3, not anything else there
    if (url.hostname === 's3.amazonaws.com' && !url.pathname.startsWith('/elevation-tiles-prod/')) return;
    e.respondWith(cacheFirst(req, TILES, { max: MAX_TILES }));   // CORS responses only (opaque ones are huge in the cache)
  }
  // everything else (USGS, NASA GIBS…) goes straight to the network
});
