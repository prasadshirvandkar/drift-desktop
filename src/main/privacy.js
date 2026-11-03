// Réglages de confidentialité du réseau, appliqués au lancement et à chaque changement
// (main.js `broadcastSettings`).
// - DNS sécurisé (`secureDns`) : « auto » passe au DNS chiffré (DNS over HTTPS) quand le
//   résolveur du système le permet, sinon reste en clair ; un fournisseur nommé impose le
//   DNS chiffré chez lui, sans repli ; « off » laisse le DNS du système.
// - HTTPS d'abord (`httpsFirst`) : une page demandée en http:// l'est d'abord en https://
//   (règle `before` de src/main/adblock.js, avant que rien ne parte en clair). Si le site
//   ne répond pas en HTTPS, ou renvoie lui-même vers http://, la page se charge en http://
//   avec un avertissement, et le site reste en http:// jusqu'à la fermeture de Drift.
//   Jamais pour les adresses locales (localhost, réseau privé, noms sans point).
// - Liens nettoyés (`stripTracking`) : les paramètres de suivi (utm_*, fbclid, gclid…,
//   liste de window.js `cleanUrl`) sont retirés de l'adresse d'une page ou d'un cadre
//   avant que la requête ne parte ; le site ne les reçoit jamais.
// - Référent réduit (`trimReferrer`) : vers un autre site, l'en-tête Referer ne donne que
//   l'origine de la page (https://site.fr/), jamais son chemin ni ses paramètres, même si
//   la page demande « unsafe-url ».
// - WebRTC (`webrtcProtect`) : un appel vidéo ou une page qui ouvre une connexion WebRTC
//   n'apprend pas l'adresse IP locale du Mac (réseau privé, VPN) : seule l'interface
//   publique par défaut sert (« default_public_interface_only »). Les appels marchent.
// - Rebonds (`bounceProtect`) : un lien qui passe par un redirecteur connu
//   (google.com/url?q=, l.facebook.com/l.php?u=…) va droit à sa destination ; et un site
//   traversé seulement au milieu d'une chaîne de redirections, jamais visité pour de bon
//   (absent de l'historique), voit ses cookies et ses données effacés peu après.
// - Empreinte (`fingerprintProtect`) : ce que lisent canvas, WebGL et audio reçoit un bruit
//   infime, tiré d'une graine propre au site et au lancement (stable pour le site le temps
//   de la session, différente d'un site à l'autre et d'un lancement à l'autre) ; le nom du
//   GPU est générique, le nombre de cœurs fixé à 8 (src/preload/page.js `farble`).
// - Cookies tiers bloqués (`blockThirdPartyCookies`) : une requête vers un autre site que
//   celui de l'onglet part sans ses cookies et n'en reçoit aucun ; dans un cadre d'un autre
//   site, `document.cookie` et `cookieStore` sont vides (src/preload/page.js).
// - Global Privacy Control (`globalPrivacyControl`) : chaque requête porte « Sec-GPC: 1 »
//   et `navigator.globalPrivacyControl` vaut true : le refus de la vente et du partage de
//   vos données, que la loi oblige certains sites à respecter.
const { app, ipcMain, webContents } = require('electron');
const net = require('net');
const crypto = require('crypto');
const { store } = require('./store');
const adblock = require('./adblock');

const DNS = {
  cloudflare: ['https://chrome.cloudflare-dns.com/dns-query'],
  google: ['https://dns.google/dns-query{?dns}'],
  quad9: ['https://dns.quad9.net/dns-query'],
};
const DNS_MODES = ['auto', 'off', ...Object.keys(DNS)];

const applied = { dns: null, httpsFirst: null, stripTracking: null, cookies: null, gpc: null, referrer: null, webrtc: null, bounce: null, safe: null };
const hooks = { local: null, toast: null }; // pour les tests : (host) => adresse locale ?
const plainOk = new Set(); // hôtes restés en http:// (pas de HTTPS, ou renvoi vers http://)
const upgraded = new Map(); // hôte -> moment de la dernière montée en https://
const LOOP_MS = 4000;
// Échecs qui disent « pas de HTTPS ici » (et non « pas de réseau »).
const NO_HTTPS = new Set([-100, -101, -102, -107, -109, -113, -117, -118, -324, -501]);
const sessions = []; // WeakRef des sessions des pages
const attachedSes = new WeakSet();
const COOKIE_CHANNEL = 'orbe-3pc'; // cookies tiers et GPC, pour chaque cadre
const isNoHttps = (code) => NO_HTTPS.has(code) || (code <= -200 && code > -300);

// { secureDnsMode, secureDnsServers } pour app.configureHostResolver.
function dnsOptions(mode) {
  if (mode === 'off') return { secureDnsMode: 'off', secureDnsServers: [] };
  if (Object.hasOwn(DNS, mode)) return { secureDnsMode: 'secure', secureDnsServers: DNS[mode] };
  return { secureDnsMode: 'automatic', secureDnsServers: [] };
}

function applyDns() {
  const mode = DNS_MODES.includes(store.state.settings.secureDns) ? store.state.settings.secureDns : 'auto';
  if (applied.dns === mode) return;
  try {
    app.configureHostResolver(dnsOptions(mode));
    applied.dns = mode;
  } catch (err) { console.error('[orbe] DNS sécurisé', err.message); }
}

// --- HTTPS d'abord ---------------------------------------------------------------
function isLocal(host) {
  if (hooks.local) return hooks.local(host);
  const h = host.replace(/^\[|\]$/g, '');
  if (!h.includes('.') && !net.isIP(h)) return true;
  if (/\.(localhost|local|lan|home|internal|test|example|invalid)$/i.test(h) || h === 'localhost') return true;
  if (net.isIPv4(h)) return /^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|0\.)/.test(h);
  if (net.isIPv6(h)) return /^(::1|f[cd]|fe80)/i.test(h);
  return false;
}

// La réponse à donner à une requête : `{ redirectURL }` vers https://, ou null.
function upgrade(details) {
  if (details.resourceType !== 'mainFrame' || details.method !== 'GET' || !/^http:\/\//i.test(details.url)) return null;
  let u;
  try { u = new URL(details.url); } catch { return null; }
  const host = u.hostname.toLowerCase();
  if (!host || plainOk.has(host) || isLocal(host)) return null;
  // Revenu en http:// juste après la montée : le site renvoie lui-même vers http://.
  const at = upgraded.get(host);
  if (at && Date.now() - at < LOOP_MS) { fallBack(host, details.webContents, null); return null; }
  upgraded.set(host, Date.now());
  u.protocol = 'https:';
  if (u.port === '80') u.port = '';
  watch(details.webContents);
  return { redirectURL: u.href };
}

function fallBack(host, wc, url) {
  plainOk.add(host);
  upgraded.delete(host);
  if (url && wc && !wc.isDestroyed()) wc.loadURL(url);
  if (wc && !wc.isDestroyed()) {
    const text = store.t('https.fallback', null, { site: host });
    if (hooks.toast) hooks.toast(wc, text);
    else { const o = require('./window').OrbeWindow.ownerOf(wc); if (o) o.toast(text); }
  }
}

// Échec du chargement en https:// d'une page montée : on revient à http://.
// Appelé par window.js avant sa page d'erreur ; true si la page repart en http://.
function recover(wc, code, url) {
  if (!isNoHttps(code)) return false;
  let u;
  try { u = new URL(url); } catch { return false; }
  const host = u.hostname.toLowerCase();
  if (u.protocol !== 'https:' || !upgraded.has(host)) return false;
  u.protocol = 'http:';
  fallBack(host, wc, u.href);
  return true;
}

// Page chargée en https:// : la montée a réussi, plus rien à surveiller pour cet hôte.
const watched = new WeakSet();
function watch(wc) {
  if (!wc || watched.has(wc)) return;
  watched.add(wc);
  wc.on('did-navigate', (e, url) => { try { const u = new URL(url); if (u.protocol === 'https:') upgraded.delete(u.hostname.toLowerCase()); } catch {} });
}

// Adresse sans ses paramètres de suivi (page ou cadre, en GET), ou null si rien à retirer.
function stripped(details) {
  if ((details.resourceType !== 'mainFrame' && details.resourceType !== 'subFrame') || details.method !== 'GET' || !details.url.includes('?')) return null;
  const clean = require('./window').cleanUrl(details.url, { product: false });
  return clean !== details.url ? clean : null;
}

// --- Rebonds ----------------------------------------------------------------------
// Redirecteurs connus : hôte (ou son domaine) -> chemin -> paramètre qui porte la destination.
const REDIRECTORS = [
  [/(^|\.)google\.[a-z.]+$/, /^\/url$/, ['q', 'url']],
  [/^l\.facebook\.com$|^lm\.facebook\.com$|^l\.messenger\.com$/, /^\/l\.php$/, ['u']],
  [/^l\.instagram\.com$/, /^\/$/, ['u']],
  [/(^|\.)youtube\.com$/, /^\/redirect$/, ['q']],
  [/^out\.reddit\.com$/, /^\/.*/, ['url']],
  [/^(www\.)?linkedin\.com$/, /^\/redir\/redirect/, ['url']],
  [/^steamcommunity\.com$/, /^\/linkfilter\/?$/, ['url', 'u']],
  [/^(www\.)?bing\.com$/, /^\/ck\/a$/, ['u']],
  [/(^|\.)duckduckgo\.com$/, /^\/l\/?$/, ['uddg']],
  [/^click\.linksynergy\.com$/, /.*/, ['murl']],
  [/^(www\.)?awin1\.com$/, /^\/cread\.php$/, ['ued', 'p']],
  [/^disq\.us$/, /^\/url$/, ['url']],
];

// Destination d'un lien de redirecteur connu, ou null.
function unwrap(url) {
  let u;
  try { u = new URL(url); } catch { return null; }
  const host = u.hostname.toLowerCase();
  for (const [h, p, keys] of REDIRECTORS) {
    if (!h.test(host) || !p.test(u.pathname)) continue;
    for (const k of keys) {
      let v = u.searchParams.get(k);
      if (!v) continue;
      // Bing encode la destination en base64 précédée de « a1 ».
      if (k === 'u' && /bing\.com$/.test(host) && v.startsWith('a1')) { try { v = Buffer.from(v.slice(2).replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString(); } catch { continue; } }
      if (/^https?:\/\//i.test(v) && !/^https?:\/\/[^/]*@/i.test(v)) return v;
    }
  }
  return null;
}

const bounce = { delay: 30e3, pending: new Map(), cleared: [] }; // site -> minuteur
const visitedSite = (site) => Object.values(store.state.history || {}).some((h) => h && h.url && (adblock.hostOf(h.url) === site || adblock.hostOf(h.url).endsWith('.' + site)));

// Les sites du milieu d'une chaîne : ni celui d'où part la navigation, ni celui où elle arrive.
function bounced(chain, from, to) {
  const site = (h) => adblock.registrableDomain(h) || h;
  const ends = new Set([from, to].filter(Boolean).map(site));
  return [...new Set(chain.filter(Boolean).map(site))].filter((s) => !ends.has(s));
}

function scheduleClear(ses, site) {
  if (bounce.pending.has(site) || visitedSite(site)) return;
  bounce.pending.set(site, setTimeout(async () => {
    bounce.pending.delete(site);
    // Visité entre-temps : c'est un vrai site pour l'utilisateur.
    if (visitedSite(site)) return;
    await require('./forget').forget(ses, `https://${site}/`, { history: false }).catch(() => {});
    bounce.cleared.push(site);
    if (bounce.cleared.length > 100) bounce.cleared.shift();
  }, bounce.delay));
}

function watchBounces(wc) {
  let nav = null;
  wc.on('did-start-navigation', (e, url, inPlace, isMain) => {
    if (!isMain || inPlace) return;
    nav = { from: adblock.hostOf(wc.getURL()), chain: [adblock.hostOf(url)] };
  });
  wc.on('did-redirect-navigation', (e, url, inPlace, isMain) => {
    if (isMain && nav) nav.chain.push(adblock.hostOf(url));
  });
  wc.on('did-navigate', (e, url) => {
    const n = nav;
    nav = null;
    if (!n || !applied.bounce || n.chain.length < 2) return;
    for (const site of bounced(n.chain.slice(0, -1), n.from, adblock.hostOf(url))) scheduleClear(wc.session, site);
  });
}

// Règle passée au bloqueur (une seule redirection pour tout) : redirecteur sauté, lien nettoyé, HTTPS.
function before(details) {
  // Site dangereux : la requête s'arrête là (src/main/safe-browsing.js).
  const danger = require('./safe-browsing').check(details);
  if (danger) return danger;
  const target = applied.bounce && details.resourceType === 'mainFrame' && details.method === 'GET' ? unwrap(details.url) : null;
  if (target) details = { ...details, url: target };
  const clean = applied.stripTracking ? stripped(details) : null;
  const d = clean ? { ...details, url: clean } : details;
  const up = applied.httpsFirst ? upgrade(d) : null;
  if (up) return up;
  return clean ? { redirectURL: clean } : target ? { redirectURL: target } : null;
}

function applyHttpsFirst() {
  const on = store.state.settings.httpsFirst !== false;
  const strip = store.state.settings.stripTracking !== false;
  const b = store.state.settings.bounceProtect !== false;
  const safe = store.state.settings.safeBrowsing !== false;
  if (applied.httpsFirst === on && applied.stripTracking === strip && applied.bounce === b && applied.safe === safe) return;
  applied.httpsFirst = on;
  applied.stripTracking = strip;
  applied.bounce = b;
  applied.safe = safe;
  adblock.setBefore(on || strip || b || safe ? before : null);
}

// --- Cookies tiers ---------------------------------------------------------------
const blocking = () => store.state.settings.blockThirdPartyCookies !== false;
const gpc = () => store.state.settings.globalPrivacyControl !== false;

// Requête d'un site vers un autre (jamais la page elle-même).
function crossSite(details) {
  if (details.resourceType === 'mainFrame') return false;
  const host = adblock.hostOf(details.url);
  const top = adblock.firstPartyHost(details);
  return !!host && !!top && !adblock.sameSite(host, top);
}

// Referer d'une requête vers un autre site, réduit à l'origine ; null s'il n'y a rien à changer.
function trimmed(referrer, url) {
  if (!referrer) return null;
  let r;
  try { r = new URL(referrer); } catch { return null; }
  const host = adblock.hostOf(url);
  if (!host || adblock.sameSite(host, r.hostname)) return null;
  const origin = r.origin + '/';
  return referrer === origin ? null : origin;
}

function onRequest(details, callback) {
  const strip = applied.cookies && crossSite(details);
  const keys = Object.keys(details.requestHeaders);
  const refKey = applied.referrer ? keys.find((k) => k.toLowerCase() === 'referer') : null;
  const ref = refKey ? trimmed(details.requestHeaders[refKey], details.url) : null;
  if (!strip && !applied.gpc && !ref) return callback({});
  const headers = { ...details.requestHeaders };
  if (strip) for (const k of keys) if (k.toLowerCase() === 'cookie') delete headers[k];
  if (ref) headers[refKey] = ref;
  if (applied.gpc) headers['Sec-GPC'] = '1';
  callback({ requestHeaders: headers });
}

function stripResponse(details, callback) {
  if (!details.responseHeaders || !crossSite(details)) return callback({});
  const headers = { ...details.responseHeaders };
  let changed = false;
  for (const k of Object.keys(headers)) if (k.toLowerCase() === 'set-cookie') { delete headers[k]; changed = true; }
  callback(changed ? { responseHeaders: headers } : {});
}

// Un seul écouteur par sorte et par session (comme onBeforeRequest) : posé tant qu'il sert.
function hookHeaders(ses) {
  try {
    const req = applied.cookies || applied.gpc || applied.referrer;
    ses.webRequest.onBeforeSendHeaders(req ? adblock.FILTER : null, req ? onRequest : null);
    ses.webRequest.onHeadersReceived(applied.cookies ? adblock.FILTER : null, applied.cookies ? stripResponse : null);
  } catch (err) { console.error('[orbe] en-têtes', err.message); }
}

function eachSession(fn) {
  for (let i = sessions.length - 1; i >= 0; i--) { const s = sessions[i].deref(); if (s) fn(s); else sessions.splice(i, 1); }
}

// Sessions des pages (src/main/sessions.js).
function attach(ses) {
  if (!ses || attachedSes.has(ses)) return;
  attachedSes.add(ses);
  sessions.push(new WeakRef(ses));
  if (applied.cookies || applied.gpc || applied.referrer) hookHeaders(ses);
}

// Un cadre demande s'il doit cacher ses cookies : il est d'un autre site que l'onglet.
// Graine d'empreinte d'un site : clé tirée à chaque lancement, puis HMAC du site.
const launchKey = crypto.randomBytes(32);
const fpSeed = (host) => crypto.createHmac('sha256', launchKey).update(adblock.registrableDomain(host) || host).digest().readUInt32LE(0);

// Réponse : { hide, gpc, fp } (src/preload/page.js) ; `fp` : graine, ou 0 sans protection.
ipcMain.on(COOKIE_CHANNEL, (e) => {
  let hide = false;
  let fp = 0;
  try {
    const f = e.senderFrame;
    const top = f && (f.top || f);
    const topHost = top ? adblock.hostOf(top.url) : '';
    if (store.state.settings.fingerprintProtect !== false && topHost) fp = fpSeed(topHost) || 1;
    if (blocking() && f && f.top && f !== f.top) {
      const host = adblock.hostOf(f.url);
      const top = adblock.hostOf(f.top.url);
      hide = !!host && !!top && !adblock.sameSite(host, top);
    }
  } catch {}
  e.returnValue = { hide, gpc: gpc(), fp };
});

function applyHeaders() {
  const cookies = blocking();
  const g = gpc();
  const ref = store.state.settings.trimReferrer !== false;
  if (applied.cookies === cookies && applied.gpc === g && applied.referrer === ref) return;
  applied.cookies = cookies;
  applied.gpc = g;
  applied.referrer = ref;
  eachSession(hookHeaders);
}

// --- WebRTC ------------------------------------------------------------------------
const rtcPolicy = () => (store.state.settings.webrtcProtect !== false ? 'default_public_interface_only' : 'default');
function rtc(wc) {
  try { if (!wc.isDestroyed()) wc.setWebRTCIPHandlingPolicy(rtcPolicy()); } catch {}
}
// Chaque page à sa création (main.js `web-contents-created`).
function watchContents(wc) { rtc(wc); watchBounces(wc); }
function applyRtc() {
  const p = rtcPolicy();
  if (applied.webrtc === p) return;
  applied.webrtc = p;
  for (const wc of webContents.getAllWebContents()) rtc(wc);
}

// --- Rapport (panneau du site) -------------------------------------------------------
// Total depuis le premier lancement : celui des sessions passées (gardé à la fermeture), plus celle-ci.
let base = null;
function savedTotal() {
  if (!base) { const s = store.state.blockedTotal; base = s && Number.isFinite(s.n) ? { n: s.n, since: s.since || Date.now() } : { n: 0, since: Date.now() }; }
  return base;
}
function saveTotal() {
  const b = savedTotal();
  store.state.blockedTotal = { n: b.n + adblock.stats().blockedTotal, since: b.since };
}
// { page: [[domaine, n], …] (8 au plus), others, total, since } pour l'onglet `wcId`.
function report(wcId) {
  const all = adblock.sitesOf(wcId);
  const b = savedTotal();
  return { page: all.slice(0, 8), others: all.slice(8).reduce((n, [, k]) => n + k, 0), total: b.n + adblock.stats().blockedTotal, since: b.since };
}

function apply() {
  if (!app.isReady()) return;
  savedTotal();
  applyRtc();
  applyDns();
  applyHttpsFirst();
  applyHeaders();
}

module.exports = { fpSeed, report, saveTotal, unwrap, bounced, bounce, watchContents, trimmed, before, stripped, attach, crossSite, apply, recover, dnsOptions, DNS, DNS_MODES, applied, hooks, upgrade, isLocal, plainOk, upgraded };
