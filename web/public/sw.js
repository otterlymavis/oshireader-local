// Keeps the app itself available offline; posts are in IndexedDB. Always
// prefers the network, so a new version shows up at once.
const CACHE = "oshireader-1";
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  if (event.request.method !== "GET" || url.origin !== location.origin || url.pathname.startsWith("/api/")) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const response = await fetch(event.request);
      if (response.ok) event.waitUntil(cache.put(event.request, response.clone()));
      return response;
    } catch (error) {
      const stored = await cache.match(event.request);
      if (stored) return stored;
      throw error;
    }
  })());
});
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  // The page knows how to show it; without one, the address tells the new page.
  const target = event.notification.data ?? null;
  event.waitUntil((async () => {
    const [client] = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    if (!client) return self.clients.openWindow(target ? `/#open=${encodeURIComponent(JSON.stringify(target))}` : "/");
    client.postMessage({ open: target });
    return client.focus();
  })());
});
