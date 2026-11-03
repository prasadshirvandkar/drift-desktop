// Navigation sécurisée : une page d'un site connu pour l'hameçonnage ou les logiciels
// malveillants ne se charge pas ; un avertissement d'Orbe la remplace (feuille « danger »,
// comme celle d'un certificat refusé), avec « Revenir en lieu sûr » et, caché sous
// « Détails », « Ouvrir quand même ».
// Les listes viennent de sources ouvertes (pas de clé, rien n'est envoyé : la vérification
// se fait sur le Mac), téléchargées et remises à jour toutes les 12 heures :
//   - Phishing Hosts Blocklist et Malicious Hosts Blocklist (malware-filter, d'après
//     OpenPhish, PhishTank, URLhaus…) ;
//   - Phishing.Database (domaines d'hameçonnage actifs).
// Chaque hôte est gardé sous forme d'empreinte de 64 bits, dans un tableau trié écrit tel
// quel sur le disque : ~3 Mo pour 400 000 sites, lu sans rien recalculer au lancement.
// Dans un fil à part (compileApart) : compiler, rendre la table, rien d'autre.
const { isMainThread, parentPort, workerData } = require('worker_threads');
if (!isMainThread && workerData && workerData.texts) {
  setImmediate(() => { const table = module.exports.compile(workerData.texts); parentPort.postMessage(table.buffer, [table.buffer]); });
}
const { app, net } = isMainThread ? require('electron') : {};
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { store } = isMainThread ? require('./store') : {};
const adblock = isMainThread ? require('./adblock') : null;

const FEEDS = [
  { id: 'phishing-filter', url: 'https://malware-filter.gitlab.io/malware-filter/phishing-filter-hosts.txt' },
  { id: 'malware-filter', url: 'https://malware-filter.gitlab.io/malware-filter/urlhaus-filter-hosts.txt' },
  { id: 'phishing-database', url: 'https://raw.githubusercontent.com/Phishing-Database/Phishing.Database/master/phishing-domains-ACTIVE.txt' },
];
const REFRESH = 12 * 36e5;
// Plateformes où n'importe qui publie : jamais bloquées entières, seulement le sous-domaine listé.
const PLATFORMS = new Set(['google.com', 'github.io', 'github.com', 'microsoft.com', 'live.com', 'apple.com', 'amazonaws.com', 'cloudfront.net', 'web.app', 'firebaseapp.com', 'pages.dev', 'workers.dev', 'vercel.app', 'netlify.app', 'blogspot.com', 'wordpress.com', 'wixsite.com', 'weebly.com', 'dropbox.com', 'sharepoint.com', 'azurewebsites.net', 'herokuapp.com', 'glitch.me', 'repl.co', 'ngrok.io', '000webhostapp.com', 'square.site', 'webflow.io', 'framer.app', 'notion.site']);

const state = { dir: '', table: null, at: 0, updating: null, error: '' };
const hooks = { fetch: null }; // pour les tests : (url) => texte
const allowed = new WeakMap(); // session -> Set(hôtes ouverts quand même, jusqu'à la fermeture)
let timer = null;
const stopped = new WeakMap(); // webContents -> adresse arrêtée (window.js ne montre pas sa page d'erreur)

const file = () => path.join(state.dir, 'safe-browsing.bin');
const enabled = () => store.state.settings.safeBrowsing !== false;
const hash = (host) => crypto.createHash('md5').update(host).digest().readBigUInt64LE(0);

// Une ligne de liste → un hôte ('' si ce n'en est pas un).
function hostOfLine(line) {
  let s = line.trim().toLowerCase();
  if (!s || s[0] === '#' || s[0] === '!') return '';
  s = s.replace(/^(0\.0\.0\.0|127\.0\.0\.1)\s+/, '');
  if (/^[a-z]+:\/\//.test(s)) { try { s = new URL(s).hostname; } catch { return ''; } }
  s = s.split(/[\s/#]/)[0].replace(/\.$/, '');
  return /^[a-z0-9.-]+\.[a-z0-9-]{2,}$/.test(s) && !PLATFORMS.has(s) ? s : '';
}

// Textes des listes → tableau trié d'empreintes (sans doublon).
function compile(texts) {
  const set = new Set();
  for (const text of texts) for (const line of String(text).split('\n')) { const h = hostOfLine(line); if (h) set.add(h); }
  const table = new BigUint64Array(set.size);
  let i = 0;
  for (const h of set) table[i++] = hash(h);
  table.sort();
  return table;
}

// La même chose hors du fil principal (~0,7 s pour 400 000 sites) : l'interface ne gèle pas.
function compileApart(texts) {
  const { Worker } = require('worker_threads');
  return new Promise((resolve) => {
    let w;
    try { w = new Worker(__filename, { workerData: { texts } }); } catch { resolve(compile(texts)); return; }
    w.once('message', (buf) => resolve(new BigUint64Array(buf)));
    w.once('error', () => resolve(compile(texts)));
  });
}

function has(table, h) {
  let lo = 0;
  let hi = table.length - 1;
  while (lo <= hi) {
    const mid = (lo + hi) >>> 1;
    const v = table[mid];
    if (v === h) return true;
    if (v < h) lo = mid + 1; else hi = mid - 1;
  }
  return false;
}

// L'hôte, ou l'un de ses parents jusqu'au domaine enregistrable, est-il listé ?
function listedHost(host) {
  const table = state.table;
  if (!table || !table.length || !host) return '';
  const site = adblock.registrableDomain(host) || host;
  let h = host;
  for (;;) {
    if (has(table, hash(h))) return h;
    if (h === site || PLATFORMS.has(h)) return '';
    const i = h.indexOf('.');
    if (i < 0) return '';
    h = h.slice(i + 1);
    if (PLATFORMS.has(h)) return '';
  }
}

function isAllowed(ses, host) {
  const set = ses && allowed.get(ses);
  return !!set && set.has(host);
}
function allow(ses, host) {
  if (!ses) return;
  if (!allowed.has(ses)) allowed.set(ses, new Set());
  allowed.get(ses).add(host);
}

// Règle du bloqueur (src/main/privacy.js `before`) : null, ou `{ cancel: true }` et
// l'avertissement sur l'onglet.
function check(details) {
  if (!enabled() || (details.resourceType !== 'mainFrame' && details.resourceType !== 'subFrame')) return null;
  const host = adblock.hostOf(details.url);
  const listed = listedHost(host);
  if (!listed) return null;
  const wc = details.webContents;
  if (wc && isAllowed(wc.session, host)) return null;
  if (details.resourceType === 'mainFrame' && wc) { stopped.set(wc, details.url); setImmediate(() => warn(wc, details.url, host)); }
  return { cancel: true };
}

// L'avertissement : « Revenir en lieu sûr » (page précédente, ou l'onglet se ferme) ou « Ouvrir quand même ».
const hooksWarn = { opened: null }; // pour les tests : (sheet) => void
async function warn(wc, url, host) {
  if (wc.isDestroyed()) return;
  const sheets = require('./sheets');
  const sheet = sheets.open(wc, 'danger', { host, url: url.slice(0, 500) }, { cover: true, untilNavigation: false });
  if (!sheet) return;
  if (hooksWarn.opened) hooksWarn.opened(sheet);
  const choice = await sheet.result;
  if (wc.isDestroyed()) return;
  if (choice === 'proceed') {
    allow(wc.session, host);
    wc.loadURL(url).catch(() => {});
  } else if (choice === 'back') {
    const nav = wc.navigationHistory;
    if (nav.canGoBack()) nav.goBack();
    else {
      // Rien avant : l'onglet se ferme (lien ouvert dans un nouvel onglet).
      for (const rt of require('./window').live.values()) if (rt.wc === wc) { rt.owner.close(rt.id, { ask: false }); break; }
    }
  }
}

// --- Listes ---------------------------------------------------------------------
function load() {
  try {
    const buf = fs.readFileSync(file());
    if (buf.length % 8) throw new Error('taille');
    state.table = new BigUint64Array(buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.length));
    state.at = fs.statSync(file()).mtimeMs;
  } catch { state.table = null; state.at = 0; }
}

async function download(url) {
  if (hooks.fetch) return hooks.fetch(url);
  const res = await net.fetch(url, { cache: 'no-store' });
  if (!res.ok) throw new Error('HTTP ' + res.status);
  return res.text();
}

// Télécharge les listes ; il en faut au moins une pour remplacer la table.
function update() {
  if (state.updating) return state.updating;
  state.updating = (async () => {
    const texts = [];
    state.error = '';
    for (const f of FEEDS) {
      try {
        const text = await download(f.url);
        if (typeof text !== 'string' || text.split('\n', 101).length < 100) throw new Error('format');
        texts.push(text);
      } catch (err) { state.error = `${f.id}: ${err.message}`; }
    }
    if (!texts.length) return false;
    const table = await compileApart(texts);
    fs.mkdirSync(state.dir, { recursive: true });
    fs.writeFileSync(file() + '.tmp', Buffer.from(table.buffer));
    fs.renameSync(file() + '.tmp', file());
    state.table = table;
    state.at = Date.now();
    return true;
  })().finally(() => { state.updating = null; });
  return state.updating;
}

function start({ dir, download: allowDownload = true } = {}) {
  state.dir = dir || path.join(app.getPath('userData'), 'filters');
  load();
  if (!allowDownload) return;
  const due = () => enabled() && Date.now() - state.at > REFRESH;
  if (due()) update().catch(() => {});
  clearInterval(timer);
  timer = setInterval(() => { if (due()) update().catch(() => {}); }, 36e5);
  if (timer.unref) timer.unref();
}

// L'échec de chargement vient-il de nous ? (window.js, `did-fail-load`)
const stoppedHere = (wc, url) => stopped.get(wc) === url;

const status = () => ({ sites: state.table ? state.table.length : 0, updated: state.at, error: state.error });

module.exports = { stoppedHere, start, update, check, listedHost, hostOfLine, compile, status, hooks, hooksWarn, state, allow };
