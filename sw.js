/* Saved Archive — mobile-friendly service worker.
 *
 * Cache policy
 *  - same-origin static shell + manifest + thumbnails: cache-first /
 *    stale-while-revalidate (offline-friendly)
 *  - signed media through ig-archive-media / Hugging Face: NETWORK ONLY.
 *    Those URLs carry short-lived HMAC tokens (?t=...); caching them would
 *    outlive the token and break gated media, so they are never handed to the
 *    Cache API. The browser's own HTTP cache still honours their TTL.
 *  - personal state (Gist, state Worker, /api/*, media-token): NETWORK ONLY.
 *  - Cache-Control: no-store / private / no-cache / max-age=0 is never cached.
 */
const VERSION = "saved-mobile-v1";
const SHELL_CACHE = VERSION + "-shell";
const DATA_CACHE = VERSION + "-data";

// Small app-shell files only. The 33 MB manifest is cached on first fetch,
// not at install time, so registration stays fast.
const SHELL = [
  "./",
  "./index.html",
  "./404.html",
  "./app.css",
  "./app.js",
  "./config.js",
  "./gallery/",
  "./gallery/index.html",
  "./gallery/style.css",
  "./gallery/app.js",
  "./gallery/config.js",
  "./gallery/static-api.js",
  "./gallery/accounts.json"
];

const STATE_RE = /\/api\/|api\.github\.com\/gists|ig-archive-state|ig-archive-gallery|ig-archive-media|media-token|gist|cloud\/|([?&]id=default)/i;
const SIGNED_RE = /huggingface\.co|ig-archive-media|[?&](t|token|sig|signature|X-Amz-Signature)=/i;
const DATA_RE = /(^|\/)manifest\.json$|(^|\/)static_overrides\.json$|(^|\/)accounts\.json$/;
const SHELL_RE = /\.(?:html|css|js|json|svg|png|jpe?g|webp|ico|woff2?)$/i;

function isState(url) {
  return STATE_RE.test(url.href);
}
function isSignedMedia(url) {
  return SIGNED_RE.test(url.href);
}
function isData(url) {
  return DATA_RE.test(url.pathname);
}
function isCacheableResponse(res) {
  if (!res || !res.ok) return false;
  const cc = (res.headers.get("cache-control") || "").toLowerCase();
  return !/\bno-store\b/.test(cc)
    && !/\bprivate\b/.test(cc)
    && !/\bno-cache\b/.test(cc)
    && !/max-age\s*=\s*0\b/.test(cc);
}
function withCachedAt(res) {
  const headers = new Headers(res.headers);
  headers.set("sw-cached-at", String(Date.now()));
  return new Response(res.body, {
    status: res.status,
    statusText: res.statusText,
    headers: headers
  });
}
function staleByTtl(res) {
  const cc = (res.headers.get("cache-control") || "").toLowerCase();
  const match = /(?:^|,)\s*max-age\s*=\s*(\d+)/.exec(cc);
  if (!match) return false; // no TTL: normal stale-while-revalidate
  const at = Number(res.headers.get("sw-cached-at") || 0);
  return !!at && Date.now() - at >= Number(match[1]) * 1000;
}

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(SHELL_CACHE);
    // One missing file must not abort the whole install.
    await Promise.allSettled(
      SHELL.map((path) => cache.add(new Request(path, { cache: "reload" })))
    );
    await self.skipWaiting();
  })());
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys
      .filter((key) => key.startsWith("saved-mobile-") && key !== SHELL_CACHE && key !== DATA_CACHE)
      .map((key) => caches.delete(key)));
    await self.clients.claim();
  })());
});

// Cache-first with background revalidation for static assets, manifest and
// same-origin thumbnails. Signed/proxied media and personal state never enter.
async function staleWhileRevalidate(req, url) {
  const cache = await caches.open(isData(url) ? DATA_CACHE : SHELL_CACHE);
  const key = new Request(url.pathname, { credentials: "same-origin" });
  const cached = (await cache.match(key)) || (await cache.match(req, { ignoreSearch: true }));
  const network = fetch(req).then(async (res) => {
    if (isCacheableResponse(res)) {
      try { await cache.put(key, withCachedAt(res.clone())); } catch (_) {}
    }
    return res;
  }).catch(() => null);

  if (cached) {
    if (staleByTtl(cached)) network.catch(() => {}); // beyond max-age: revalidate
    return cached;
  }
  const fresh = await network;
  if (fresh) return fresh;
  const shell = await caches.open(SHELL_CACHE);
  const fallback = (await shell.match("./index.html")) ||
    (await shell.match("./"));
  if (fallback) return fallback;
  return new Response("Saved Archive is offline and has no cached copy.",
    { status: 503, headers: { "Content-Type": "text/plain; charset=utf-8" } });
}

// Navigations prefer the network, fall back to the cached page offline.
async function navigate(req, url) {
  try {
    const res = await fetch(req);
    if (res && res.ok) {
      const cache = await caches.open(SHELL_CACHE);
      try { await cache.put(new Request(url.pathname, { credentials: "same-origin" }), res.clone()); } catch (_) {}
      return res;
    }
    throw new Error("network response not ok");
  } catch (_) {
    const cache = await caches.open(SHELL_CACHE);
    const hit = (await cache.match(new Request(url.pathname, { credentials: "same-origin" }))) ||
      (await cache.match(req, { ignoreSearch: true })) ||
      (await cache.match("./index.html", { ignoreSearch: true }));
    if (hit) return hit;
    return new Response("Saved Archive is offline and has no cached page.",
      { status: 503, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  }
}

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;
  let url;
  try { url = new URL(req.url); } catch (_) { return; }

  // Cross-origin = signed media proxy, Hugging Face, Gist, state Worker.
  // None of these may be cached or replayed offline.
  if (url.origin !== self.location.origin) return;
  if (isState(url) || isSignedMedia(url)) return;

  if (req.mode === "navigate") {
    event.respondWith(navigate(req, url));
    return;
  }
  if (isData(url) || SHELL_RE.test(url.pathname)) {
    event.respondWith(staleWhileRevalidate(req, url));
  }
});
