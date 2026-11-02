// Listes de filtres du bloqueur (EasyList, EasyPrivacy, filtres uBlock Origin).
// Leurs licences (GPLv3, CC BY-SA) ne permettent pas de les livrer dans Drift : elles sont
// téléchargées sur le Mac à la première utilisation, gardées dans <userData>/filters et
// remises à jour chaque semaine, comme le fait uBlock Origin. En attendant, et si le
// téléchargement échoue, src/main/adblock.js garde sa liste de domaines.
// Le masquage d'éléments est posé sur chaque page à son arrivée (feuille « user »,
// que la page ne peut ni lire ni défaire).
const { app, net } = require('electron');
const fs = require('fs');
const path = require('path');
const adblock = require('./adblock');
const { Engine } = require('./filters');

const LISTS = [
  { id: 'easylist', name: 'EasyList', url: 'https://easylist.to/easylist/easylist.txt' },
  { id: 'easyprivacy', name: 'EasyPrivacy', url: 'https://easylist.to/easylist/easyprivacy.txt' },
  { id: 'ublock', name: 'uBlock filters', url: 'https://ublockorigin.github.io/uAssets/filters/filters.txt' },
  { id: 'ublock-privacy', name: 'uBlock filters – Privacy', url: 'https://ublockorigin.github.io/uAssets/filters/privacy.txt' },
];
const WEEK = 7 * 864e5;
const MIN_LINES = 500; // en dessous, ce n'est pas une liste (page d'erreur, portail captif)

const state = { dir: '', meta: {}, built: 0, updating: null, error: '', rules: null };
const hooks = { fetch: null }; // pour les tests : (url) => texte
let timer = null;
const watched = new WeakSet();

const metaFile = () => path.join(state.dir, 'meta.json');
const listFile = (id) => path.join(state.dir, id + '.txt');

function readMeta() {
  try { state.meta = JSON.parse(fs.readFileSync(metaFile(), 'utf8')) || {}; } catch { state.meta = {}; }
}

// Les listes déjà sur le disque → un moteur ; rend le nombre de listes lues.
function build() {
  const engine = new Engine();
  let n = 0;
  for (const l of LISTS) {
    let text;
    try { text = fs.readFileSync(listFile(l.id), 'utf8'); } catch { continue; }
    engine.addList(text);
    n += 1;
  }
  if (!n) return 0;
  adblock.setEngine(engine);
  state.built = Date.now();
  state.rules = engine.stats();
  return n;
}

const looksLikeList = (text) => typeof text === 'string' && /^\s*(\[Adblock|!)/.test(text) && text.split('\n', MIN_LINES + 1).length > MIN_LINES;

async function download(url) {
  if (hooks.fetch) return hooks.fetch(url);
  const res = await net.fetch(url, { cache: 'no-store' });
  if (!res.ok) throw new Error('HTTP ' + res.status);
  return res.text();
}

// Télécharge toutes les listes (une liste en échec garde sa version d'avant), puis reconstruit.
function update() {
  if (state.updating) return state.updating;
  state.updating = (async () => {
    let changed = 0;
    state.error = '';
    for (const l of LISTS) {
      try {
        const text = await download(l.url);
        if (!looksLikeList(text)) throw new Error('format');
        fs.mkdirSync(state.dir, { recursive: true });
        fs.writeFileSync(listFile(l.id) + '.tmp', text);
        fs.renameSync(listFile(l.id) + '.tmp', listFile(l.id));
        state.meta[l.id] = { at: Date.now() };
        changed += 1;
      } catch (err) {
        state.error = `${l.name}: ${err.message}`;
        console.error('[orbe] listes de filtres', state.error);
      }
    }
    if (changed) {
      try { fs.writeFileSync(metaFile(), JSON.stringify(state.meta)); } catch {}
      build();
    }
    return changed;
  })().finally(() => { state.updating = null; });
  return state.updating;
}

const stale = () => LISTS.some((l) => !state.meta[l.id] || Date.now() - state.meta[l.id].at > WEEK || !fs.existsSync(listFile(l.id)));

// Au lancement (après l'affichage de la fenêtre) : listes du disque, puis mise à jour si besoin.
function start({ dir, download: allowDownload = true } = {}) {
  state.dir = dir || path.join(app.getPath('userData'), 'filters');
  readMeta();
  build();
  if (!allowDownload) return;
  if (stale()) update().catch(() => {});
  clearInterval(timer);
  timer = setInterval(() => { if (stale()) update().catch(() => {}); }, 6 * 36e5);
  if (timer.unref) timer.unref();
}

// Masquage : posé à chaque arrivée sur une page du cadre principal.
function watch(wc) {
  if (!wc || watched.has(wc)) return;
  watched.add(wc);
  wc.on('did-navigate', (e, url) => {
    if (!/^https?:/i.test(url)) return;
    const css = adblock.cssFor(url);
    if (css) wc.insertCSS(css, { cssOrigin: 'user' }).catch(() => {});
  });
}

function status() {
  const at = LISTS.map((l) => (state.meta[l.id] ? state.meta[l.id].at : 0)).filter(Boolean);
  return { lists: LISTS.map((l) => l.name), updated: at.length ? Math.min(...at) : 0, ready: !!adblock.getEngine(), updating: !!state.updating, error: state.error, rules: state.rules };
}

module.exports = { start, update, build, watch, status, hooks, LISTS, state, looksLikeList };
