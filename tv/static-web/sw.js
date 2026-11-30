// the app's own files, kept for starting offline: the network first (a new version comes in at once),
// the copy when there's none. everything else (tmdb, addons, videos) goes straight to the network
var CACHE = "noonix-tv-@VERSION@"
var SHELL = ["./", "index.html", "app.js", "style.css", "manifest.webmanifest", "fonts/InterVariable.ttf", "icons/icon-512.png"]

self.addEventListener("install", function (e) {
    e.waitUntil(caches.open(CACHE).then(function (c) { return c.addAll(SHELL) }).then(function () { return self.skipWaiting() }))
})

self.addEventListener("activate", function (e) {
    e.waitUntil(caches.keys().then(function (keys) {
        return Promise.all(keys.filter(function (k) { return k !== CACHE }).map(function (k) { return caches.delete(k) }))
    }).then(function () { return self.clients.claim() }))
})

self.addEventListener("fetch", function (e) {
    var req = e.request
    if (req.method !== "GET" || new URL(req.url).origin !== self.location.origin) return
    // videos and ranges never go through the cache
    if (req.headers.has("range")) return
    e.respondWith(fetch(req).then(function (res) {
        if (res.ok) { var copy = res.clone(); caches.open(CACHE).then(function (c) { c.put(req, copy) }) }
        return res
    }).catch(function () {
        return caches.match(req).then(function (hit) { return hit || caches.match("index.html") })
    }))
})
