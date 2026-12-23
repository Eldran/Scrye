namespace Scrye.Companion.Server.Client;

/// <summary>
/// The manifest and service worker that make the companion an <b>installable</b> web app
/// rather than a page.
///
/// <para>This is not cosmetic. On iOS, Web Push is available only to a PWA the user has
/// added to the home screen — which is the entire reason §7.2 can promise notifications
/// with no hosted component. Manifest plus service worker are therefore part of the MVP,
/// not later polish (§8.1).</para>
///
/// <para>Android needs none of that for <em>notifications</em> — Chrome grants push to an
/// ordinary tab — but it is far stricter about what counts as <em>installable</em>, which
/// is why the icons below are rasters rather than the SVG this shipped with first.</para>
/// </summary>
internal static class PwaAssets
{
    /// <summary>
    /// <c>display: standalone</c> drops Safari's chrome, which matters more than it sounds:
    /// a MUD client fighting a browser toolbar for vertical space on a phone is unusable.
    /// <c>scope</c> and <c>start_url</c> are "/" because the app, the manifest and the
    /// WebSocket all share one origin — the same property that keeps CSP out of the picture.
    ///
    /// <para>The icons are PNG at exactly 192 and 512, and the SVG is deliberately <b>not</b>
    /// listed. iOS accepted a lone <c>image/svg+xml</c> entry with <c>"sizes": "any"</c>, so
    /// the gap went unnoticed; Chrome wants those two raster sizes to consider the app
    /// installable, and an SVG sized <c>any</c> has its own history of failing the check
    /// outright. Serving the SVG is still worth doing — it is the favicon — it just cannot
    /// be the thing installability rests on.</para>
    ///
    /// <para><c>purpose</c> is <c>"any maskable"</c>, which is a claim worth having checked
    /// rather than assumed: Android crops maskable icons to a circle of radius 40% of the
    /// width (76.8 px here) and the mark's furthest pixel sits 73.1 px from centre, so it
    /// survives the mask with about 4 px to spare. The dark field behind it is full-bleed,
    /// so whatever the launcher's mask shape, it only ever eats background.</para>
    /// </summary>
    internal const string Manifest = """
{
  "name": "Scrye Companion",
  "short_name": "Scrye",
  "description": "Mobile companion for the Scrye MUD client",
  "start_url": "/",
  "scope": "/",
  "display": "standalone",
  "orientation": "portrait",
  "background_color": "#0d0f12",
  "theme_color": "#0d0f12",
  "icons": [
    { "src": "/icon-192.png", "sizes": "192x192", "type": "image/png", "purpose": "any maskable" },
    { "src": "/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any maskable" }
  ]
}
""";

    /// <summary>
    /// Deliberately minimal. It caches the app shell so the UI paints instantly and survives
    /// a brief network blip, and does nothing else.
    ///
    /// <para>It must <b>never</b> touch <c>/companion</c>: WebSocket traffic does not go
    /// through <c>fetch</c>, and MUD output is live state that would be actively harmful to
    /// serve from a cache. The shell is fetched network-first so a rebuilt desktop does not
    /// leave a stale client pinned forever — a real hazard when the protocol is still
    /// changing under it.</para>
    /// </summary>
    internal const string ServiceWorker = """
// Bumped to v2 when the icons became rasters and v3 when they became the orb: the activate
// handler deletes every cache whose name is not the current one, so the rename is what
// evicts the old asset set.
const SHELL = 'scrye-shell-v3';
const SHELL_URLS = ['/', '/app.js', '/manifest.webmanifest', '/icon.svg', '/icon-192.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(SHELL).then(c => c.addAll(SHELL_URLS)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k !== SHELL).map(k => caches.delete(k))))
      .then(() => self.clients.claim()));
});

// A push arrives while the app is closed — the whole point of §7.2. iOS requires a
// *visible* notification for every push (userVisibleOnly), so there is deliberately no
// silent path here: showing nothing would get the subscription revoked.
self.addEventListener('push', e => {
  let data = { title: 'Scrye', body: '' };
  try { if (e.data) data = { ...data, ...e.data.json() }; }
  catch { if (e.data) data.body = e.data.text(); }

  e.waitUntil(self.registration.showNotification(data.title || 'Scrye', {
    body: data.body || '',
    // PNG, not the SVG: Chrome does not decode SVG for notification imagery, so the tell
    // would arrive with a blank slot where the mark should be. Safari was fine with it,
    // which is exactly why this survived unnoticed.
    icon: '/icon-192.png',
    badge: '/icon-192.png',
    tag: 'scrye',            // collapse bursts rather than stacking twenty tells
    renotify: true,
    data: { sessionId: data.sessionId || null },
  }));
});

// Tapping the notification should land in the running app if it is already open, rather
// than spawning a second window pointed at the same session.
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of all) if ('focus' in c) return c.focus();
    if (self.clients.openWindow) return self.clients.openWindow('/');
  })());
});

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  // Live data and the socket are never cached.
  if (url.pathname.startsWith('/companion')) return;
  if (e.request.method !== 'GET') return;

  // Network-first: a stale shell against a newer protocol is worse than a slow paint.
  e.respondWith(
    fetch(e.request)
      .then(res => {
        const copy = res.clone();
        caches.open(SHELL).then(c => c.put(e.request, copy)).catch(() => {});
        return res;
      })
      .catch(() => caches.match(e.request).then(hit => hit || Response.error())));
});
""";

    /// <summary>The scrying orb, the same icon as the desktop. The source of truth is
    /// packaging/icons/scrye-phone.svg: make-icons.py there writes this SVG (served as the
    /// favicon) and the two PNGs below, which are what the manifest points at. Change the
    /// artwork there and run the script; do not edit these three by hand.</summary>
    internal const string Icon = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
<linearGradient id="t" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#26313F"/>
<stop offset="1" stop-color="#0E141B"/>
</linearGradient>
<radialGradient id="o" cx=".38" cy=".3" r=".8">
<stop offset="0" stop-color="#9FE6F0"/>
<stop offset=".45" stop-color="#35C4D6"/>
<stop offset="1" stop-color="#176674"/>
</radialGradient>
</defs>
<rect width="1024" height="1024" fill="url(#t)"/>
<g transform="translate(512 512) scale(.86) translate(-512 -510)">
<path d="M330 742H694L762 872Q768 892 744 892H280Q256 892 262 872Z" fill="#E0A830"/>
<rect x="300" y="726" width="424" height="56" rx="28" fill="#FFD040"/>
<circle cx="512" cy="446" r="318" fill="url(#o)"/>
<path d="M384 330L508 446L384 562" fill="none" stroke="#0B1014" stroke-width="82" stroke-linecap="round" stroke-linejoin="round"/>
<rect x="544" y="524" width="170" height="78" rx="20" fill="#0B1014"/>
</g>
</svg>
""";

    /// <summary>The 192 px raster, base64 in source so the client stays a single assembly
    /// with no asset pipeline — the same reason the SVG is inline. Whitespace inside the
    /// literal is ignored by <see cref="Convert.FromBase64String"/>.</summary>
    internal static readonly byte[] Icon192 = Convert.FromBase64String("""
    iVBORw0KGgoAAAANSUhEUgAAAMAAAADACAMAAABlApw1AAADAFBMVEX/0ED7yj2y1KmM4OuF3uqA3Oh+2+h62ud32eZ02OVy1+Vx
    1+Vv1+Ru1uRt1uRr1eNp1eNo1ONm1OJuydVl0+Jj0+Fh0uFg0uBd0eBc0eBb0N9a0N9Zz99Yz99Xz95Wz95Vzt5Uzt5Tzt1Szd1R
    zd1Qzd1PzNxOzNxNzNxLy9tUvMpJy9tIyttHytpGydpFydpDydpCyNlAyNk+x9hAxtg8xtg7xtc7xdY4xdc2xNY1xNY1w9U1wtQ0
    wtQ0wdM0wNIzv9E8vMwzvtAzvc8zvM4yvM4yu80yussxuMoxt8gxtscwtcY9r78wtMUws8QvssMvscIvsMEur8Aurr8urb4trL0t
    q7zgqDB3on8tqbosqbosqLksprcrprcrpbYro7QqorMqobEpn7Apnq4pna0onKwom6somqonmaknmKgnl6cmlqZNi4ImlaUmlKQm
    kKAlk6MlkqIlkaAkkKAkj58kjp4jjZ0jjJwji5ojipoiiZkiiJcih5YhhpUhhZQhhJMgg5IggZAfgI8ffo2Obyowd4QefYsfeYgd
    eIc1XV8yPzwbVGAYPEUzMSUmMT8hMT0mMD4lMD4lMD0lLz0kLz0kLzwpKyckLjwkLjsjLjsjLTsjLToiLjsiLToiLTkhLToiLDki
    LDghLDkhKzghKzchKjcgLDkgKjcgKjYgKTYgKTUfKjUfKTUYLDUfKDQeKDQeKDMeJzMdKDQeJzIdJzIdJjIdJjEhJiYfIyccJTEc
    JTAcJC8bJjIbJC8bJC4bIy4aIy4aIy0aIi0aIiwRJCoZIiwRIigZISwZISsYISsUISgYICoYICkXICkXHykXHygWICoXHikXHigW
    HigWHicWHScWHSYXHSIWHCMVHSYVHCURHiMUHCUUHCQNHCEVGyMUGyQUGyMTGyMQGyATGiMTGiISGSISGSESGCESGCARGCARGB8R
    GBwRFx8OGh4QFx8QFx4PFxsQFh4QFh0PFh0PFR0PFRwPFRoOFhoOFRwOFRkNFRkOFBsNFBkMEhYLEBSTzbDuAAAQ2ElEQVR42u2c
    eVRV1xXGr8vEKMQIajTgAMokM86zIg4MgozyUFFEURQRREUFiUHlyXu5F2k62CnpYNombUqT2jZJ27RJU0mT2Brb2sl0StN5SNM5
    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
""");

    /// <summary>The 512 px raster. Chrome wants this size specifically: it is what the
    /// splash screen and the launcher icon are generated from.</summary>
    internal static readonly byte[] Icon512 = Convert.FromBase64String("""
    iVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAMAAADDpiTIAAADAFBMVEX/0ED5y0DgqDCS4u2I3+qD3el+3Oh62ud32eZ02OV31Nhv
    1+Ru1uRr1eNq1eNp1eNryNRo1OJm1OJl0+Jj0+Fi0uFg0uFf0eBd0eBc0eBb0N9a0N9Z0N9Yz99Xz95gvspVzt5Uzt5Vzd1Szd1R
    zd1PzNxNzNxLy9xKy9tJyttHytpFydpHx9dEydpCyNlByNk/x9g+x9hCxdY9xtg7xtc5xdc4xdc1xNY1w9U8wNE0wtQ0wdM0wNIz
    v9EzvtAzvc8yu80yussxuMoxt8gxtscwtcY8sMAwtMUvssMvscIvsMEur8Aurr8urb4trL0tq7wtqrssqbosqLlvlnYsprcrpbYr
    o7QqorMqoLEpn7Apnq4pnKwonKwom6somqonmaknmKgnl6cmlqYmlaUmk6Mlk6MlkqIlkaEkkKAkj58kjp4kjZ0jjJwji5siipki
    iJchhpYhhZQgg5IggpEfgI8ff44efYwhe4gdeYgcd4YnZm8yPzk0MSUmMT8mMT4aMTszMCQmMD4lMD4lMD0dMDovLyclLz0kLz0k
    LzwtLickLjwkLjsrLCYjLjsjLTsjLToiLjoiLToiLTkiLDkiLDghLDghKzghKzchKjcgKjcgKjYgKTYgKTUfKzcfKTUfKTQfKDQe
    KjYeKDQeKDMYLDQjJiUeJzMeJzIdJzIdJjIdJjEcJjIcJTEcJTAcJS8bJTAcJC8eIiMbJC8bJC4bIy4bIScaJS8aIy4aIy0aIi4a
    Ii0aIiwZIiwZISwZISsTJCsYISsSISgYICsYICoYICkUICcYHiYXHykXHygXHyYXHigXHiYWHykWHigWHicWHSgWHScXHSMWHSYW
    HCQVHSYVHCYVHCUVHCQUHyQUHCUUHCQQHSIUGyQUGyMUGyITGyMTGiMTGiITGSISGSIRGh8SGSERGR0SGCESGCARGCARGB8RGBwR
    Fx8OGR4QFx8QFx4OFxsQFh4QFh0PFh0PFhoPFR0PFRwPFRoOFRwOFRoNFRoOFBwOFBsMFBgMEhYLEBRutSHqAAAu9UlEQVR42u2d
    eZwc5ZnfW23AIFgWCBhzmMELEiAkJEACdN8jaTQSQjMajWZ0IBgQ0mjUGg2j1tSo0g4rxyZxsuxmcRInsLE93pA4l2Ov7NgyiMgf
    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
""");
}
