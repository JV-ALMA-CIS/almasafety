// Receives push notifications for the JVA Safety web app while it is closed
// or in the background, and shows them on the device. Notifications sent by
// the server (functions/src/push_callable.ts) carry a title, a body and a
// link to the page they are about; tapping one opens that page.
//
// Must live at the site root as `firebase-messaging-sw.js` — that is where
// the Firebase Messaging SDK looks for it.

// Clicking a notification opens its page — registered BEFORE the Firebase
// SDK's own click listener so it runs first. Handles both kinds:
// - shown by the SDK for a push while the app is closed/hidden (the page is
//   in the push data, `FCM_MSG.data.route`);
// - shown by the app itself while it is open (`data.route`, see
//   lib/core/services/foreground_notifications.dart).
// The page opens on THIS address (whichever one the app is used from): an
// open app window is brought forward and told which page to show
// (web/index.html listens); otherwise a new window opens on that page.
self.addEventListener("notificationclick", (event) => {
  const data = event.notification.data || {};
  const fcm = data.FCM_MSG;
  const route = (fcm && fcm.data && fcm.data.route) || data.route;
  if (!route) return;
  event.stopImmediatePropagation();
  event.notification.close();
  event.waitUntil(openPage(route));
});

/**
 * Brings the app forward on [route] ("/hazards"), or opens it there.
 *
 * @param {string} route the page.
 * @return {Promise<void>} when done.
 */
async function openPage(route) {
  // A page, briefing, or one safety-plan version.
  const allowed =
    /^(\/[a-z-]+|\/briefings\?(requirement|dailyBriefing)=[A-Za-z0-9_-]{1,200}|\/safety-plans\/version\?org=[A-Za-z0-9_-]{1,200}&plan=[A-Za-z0-9_-]{1,200}&version=[A-Za-z0-9_-]{1,200})$/;
  const page = allowed.test(route) ? route : "/notifications";
  const windows = await self.clients.matchAll({
    type: "window",
    includeUncontrolled: true,
  });
  const app = windows.find(
    (w) => new URL(w.url).origin === self.location.origin
  );
  if (app) {
    await app.focus();
    app.postMessage({type: "almasafety-open", route: page});
    return;
  }
  await self.clients.openWindow(self.location.origin + "/#" + page);
}

importScripts(
  "https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js"
);
importScripts(
  "https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js"
);

firebase.initializeApp({
  apiKey: "AIzaSyC2f4auPrNQIWYpHtoOPV1UafOBmXElsd8",
  appId: "1:585202248724:web:eb90e7f2fa5ea19b6d8b01",
  messagingSenderId: "585202248724",
  projectId: "jva-safety",
  authDomain: "jva-safety.firebaseapp.com",
  storageBucket: "jva-safety.firebasestorage.app",
});

// Messages with a `notification` part are shown automatically, and the
// webpush link opens the right page when tapped.
firebase.messaging();

// Keep offline caching and push in this ONE root-scoped worker. Firebase
// Messaging's web API registers firebase-messaging-sw.js at `/`; registering
// offline_sw.js at the same scope races it and can silently disable push.
const CACHE = 'jva-safety-app-v1';
const SLOW_NETWORK_MS = 4000;
const VERSIONED_HOSTS = ['www.gstatic.com', 'fonts.gstatic.com', 'fonts.googleapis.com'];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((cache) => cache.addAll(['./', 'index.html'])).catch(() => {}),
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys()) {
        if (key !== CACHE) await caches.delete(key);
      }
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (url.origin === self.location.origin) {
    if (url.pathname.endsWith('firebase-messaging-sw.js')) return;
    event.respondWith(networkFirst(event, request));
    return;
  }
  if (VERSIONED_HOSTS.includes(url.hostname)) {
    event.respondWith(cacheFirst(request));
  }
});

async function networkFirst(event, request) {
  const cache = await caches.open(CACHE);
  const fromNetwork = fetch(request).then(async (response) => {
    if (response && response.ok) await cache.put(request, response.clone());
    return response;
  });
  event.waitUntil(fromNetwork.catch(() => {}));
  const saved = await cache.match(request, {ignoreSearch: true});
  if (!saved) {
    try {
      return await fromNetwork;
    } catch (e) {
      if (request.mode === 'navigate') {
        const app = (await cache.match('index.html')) || (await cache.match('./'));
        if (app) return app;
      }
      throw e;
    }
  }
  const slow = new Promise((resolve) => setTimeout(() => resolve(saved), SLOW_NETWORK_MS));
  return Promise.race([fromNetwork.catch(() => saved), slow]);
}

async function cacheFirst(request) {
  const cache = await caches.open(CACHE);
  const saved = await cache.match(request);
  if (saved) return saved;
  const response = await fetch(request);
  if (response && (response.ok || response.type === 'opaque')) {
    await cache.put(request, response.clone());
  }
  return response;
}
