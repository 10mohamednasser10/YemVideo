// YemVideo service worker: lets the site be installed as an app and open without a connection.
// The page itself is always fetched fresh when online, so updates arrive straight away.
var CACHE = 'yemvideo-shell-1';
var SHELL = ['./', 'manifest.webmanifest', 'icons/icon-192.png', 'icons/icon-512.png'];

self.addEventListener('install', function (event) {
  event.waitUntil(caches.open(CACHE).then(function (cache) { return cache.addAll(SHELL); }).then(function () { return self.skipWaiting(); }));
});

self.addEventListener('activate', function (event) {
  event.waitUntil(caches.keys().then(function (names) {
    return Promise.all(names.filter(function (name) { return name !== CACHE; }).map(function (name) { return caches.delete(name); }));
  }).then(function () { return self.clients.claim(); }));
});

self.addEventListener('fetch', function (event) {
  var request = event.request;
  var url = new URL(request.url);
  // A big video kept online in several parts: joined here so it plays and seeks like one file.
  if (request.method === 'GET' && url.origin === self.location.origin && /\/yv-stream$/.test(url.pathname)) { event.respondWith(stream(request, url)); return; }
  // Only this site's own files; the online service, videos and uploads are never touched.
  if (request.method !== 'GET' || url.origin !== self.location.origin || url.pathname.indexOf('/media/') !== -1) return;
  if (request.mode === 'navigate') {
    event.respondWith(fetch(request).then(function (response) {
      if (response.ok) { var copy = response.clone(); caches.open(CACHE).then(function (cache) { cache.put('./', copy); }); }
      return response;
    }).catch(function () { return caches.match('./'); }));
    return;
  }
  event.respondWith(caches.match(request).then(function (hit) { return hit || fetch(request); }));
});

function stream(request, url) {
  var q = url.searchParams;
  if (q.get('ping')) return Promise.resolve(new Response(null, { status: 204 }));
  var first = q.get('u') || '', size = +q.get('size'), part = +q.get('part'), type = q.get('type') || 'video/mp4';
  if (!/\/storage\/v1\/object\/public\/yv-media\/[^?#]+\.p0$/.test(first) || !(size > 0) || !(part > 0)) return Promise.resolve(new Response(null, { status: 400 }));
  var range = /bytes=(\d+)-(\d*)/.exec(request.headers.get('range') || '');
  var start = range ? +range[1] : 0, end = range && range[2] ? Math.min(+range[2], size - 1) : size - 1;
  if (start >= size) return Promise.resolve(new Response(null, { status: 416, headers: { 'Content-Range': 'bytes */' + size } }));
  // One answer never goes past the end of a part; the player simply asks for the next stretch.
  var index = Math.floor(start / part);
  end = Math.min(end, Math.min((index + 1) * part, size) - 1);
  var from = start - index * part, to = end - index * part;
  return fetch(first.replace(/\.p0$/, '.p' + index), { headers: { Range: 'bytes=' + from + '-' + to } }).then(function (answer) {
    if (!answer.ok) return new Response(null, { status: 502 });
    var body = answer.status === 206 ? Promise.resolve(answer.body) : answer.blob().then(function (blob) { return blob.slice(from, to + 1); });
    return body.then(function (data) {
      return new Response(data, { status: 206, headers: { 'Content-Type': type, 'Content-Range': 'bytes ' + start + '-' + end + '/' + size,
                                                          'Content-Length': String(end - start + 1), 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' } });
    });
  }, function () { return new Response(null, { status: 502 }); });
}

// A push from the yv-push function: show it, unless YemVideo is already on screen (its bell shows it).
self.addEventListener('push', function (event) {
  var data = {};
  try { data = event.data ? event.data.json() : {}; } catch (err) {}
  var title = data.title || 'YemVideo';
  var options = { body: data.body || 'You have a new notification.', icon: 'icons/icon-192.png', badge: 'icons/badge-96.png', tag: data.tag || 'yv-push' };
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    var onScreen = list.some(function (page) { return page.visibilityState === 'visible' && page.focused; });
    if (onScreen) return;
    return self.registration.showNotification(title, options);
  }));
});

// Tapping a notification brings YemVideo to the front and opens its notifications list.
self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    var page = list.length ? list[0] : null;
    if (page) return page.focus().then(function (shown) { (shown || page).postMessage({ type: 'yv-open-notifications' }); });
    return self.clients.openWindow('./');
  }));
});
