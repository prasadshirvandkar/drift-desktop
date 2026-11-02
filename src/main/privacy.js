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
const { app } = require('electron');
const net = require('net');
const { store } = require('./store');
const adblock = require('./adblock');

const DNS = {
  cloudflare: ['https://chrome.cloudflare-dns.com/dns-query'],
  google: ['https://dns.google/dns-query{?dns}'],
  quad9: ['https://dns.quad9.net/dns-query'],
};
const DNS_MODES = ['auto', 'off', ...Object.keys(DNS)];

const applied = { dns: null, httpsFirst: null };
const hooks = { local: null, toast: null }; // pour les tests : (host) => adresse locale ?
const plainOk = new Set(); // hôtes restés en http:// (pas de HTTPS, ou renvoi vers http://)
const upgraded = new Map(); // hôte -> moment de la dernière montée en https://
const LOOP_MS = 4000;
// Échecs qui disent « pas de HTTPS ici » (et non « pas de réseau »).
const NO_HTTPS = new Set([-100, -101, -102, -107, -109, -113, -117, -118, -324, -501]);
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

function applyHttpsFirst() {
  const on = store.state.settings.httpsFirst !== false;
  if (applied.httpsFirst === on) return;
  adblock.setBefore(on ? upgrade : null);
  applied.httpsFirst = on;
}

function apply() {
  if (!app.isReady()) return;
  applyDns();
  applyHttpsFirst();
}

module.exports = { apply, recover, dnsOptions, DNS, DNS_MODES, applied, hooks, upgrade, isLocal, plainOk, upgraded };
