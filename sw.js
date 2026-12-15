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
