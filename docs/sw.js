// Service worker: shows the push notifications sent by check_stock.py.
// The message looks like {"web_push": 8030, "notification": {"title", "body", "navigate"}}.
// Newer iPhones show that format on their own; every other browser lands here.

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

self.addEventListener("push", (event) => {
  const note = { title: "Stock watch", body: "", navigate: self.registration.scope };
  try {
    const data = event.data.json();
    Object.assign(note, data.notification || data);
  } catch (err) {
    if (event.data) note.body = event.data.text();
  }
  event.waitUntil(
    self.registration.showNotification(note.title, {
      body: note.body,
      icon: "icon-192.png",
      badge: "icon-192.png",
      data: { url: note.navigate },
    })
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || self.registration.scope;
  event.waitUntil(self.clients.openWindow(url));
});
