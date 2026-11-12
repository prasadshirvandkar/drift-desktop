// Rangement des onglets du jour en groupes nommés, et noms courts des onglets, par l'IA de
// l'appareil (src/main/ai.js) — comme « Tidy Tabs » et « Tidy Tab Titles » d'Arc, ou les groupes
// de Dia. Sans Apple Intelligence, les onglets d'un même site sont regroupés sous son nom.
//
// Un groupe n'est qu'un nom posé sur chaque onglet (`tab.group`) : ses onglets se suivent dans
// le jour et la barre latérale montre le nom au-dessus du premier. Le nom court d'un onglet
// (`tab.aiTitle`) ne vaut que pour le titre dont il vient (`tab.aiTitleFor`) ; un nom donné par
// l'utilisateur (`customTitle`) passe toujours devant. Les titres et noms de sites ne servent que
// de données au modèle, qui tourne sur le Mac : rien ne part sur le réseau.
const ai = require('./ai');
const { store } = require('./store');

const AUTO_LOOSE = 6; // onglets du jour hors groupe à partir desquels le rangement automatique part
const AUTO_DELAY = 4000; // ms : laisse les onglets ouverts d'un coup arriver tous
const AUTO_REST = 120e3; // ms : jamais deux rangements automatiques plus rapprochés
const LABEL_MIN = 28; // titres plus courts : gardés tels quels
const LABEL_BATCH = 10;
const LABEL_DELAY = 1500;

const t = (k, v) => store.t(k, null, v);
const hostOf = (url) => { try { return new URL(url).hostname.replace(/^www\./, ''); } catch { return ''; } };
const web = (tab) => !!tab && /^https?:/i.test(tab.url || '');

// Titre affiché d'un onglet : nom donné, sinon nom court encore valable, sinon titre de la page.
function shownTitle(tab) {
  if (!tab) return '';
  if (tab.customTitle) return tab.customTitle;
  if (tab.aiTitle && tab.aiTitleFor === tab.title) return tab.aiTitle;
  return tab.title || '';
}

// Nom d'un site pour un groupe sans IA : « github.com » → « Github », « docs.google.com » → « Docs Google ».
function siteName(host) {
  const parts = host.split('.').filter(Boolean);
  const core = parts.length > 2 && parts[parts.length - 2].length <= 3 ? parts.slice(0, -2) : parts.slice(0, -1);
  return (core.length ? core : parts).slice(-2).map((p) => p.charAt(0).toUpperCase() + p.slice(1)).join(' ').slice(0, 32);
}

// Sans IA : un groupe par site qui a au moins deux onglets.
function byHost(list) {
  const map = new Map();
  list.forEach((x, i) => { if (x.host) map.set(x.host, [...(map.get(x.host) || []), i]); });
  return [...map].filter(([, items]) => items.length >= 2).map(([host, items]) => ({ name: siteName(host), items }));
}

// Ordre du jour où les onglets d'un groupe se suivent, à la place du premier d'entre eux.
function gather(today, groupOf) {
  const out = [];
  const done = new Set();
  for (const id of today) {
    const g = groupOf(id);
    if (!g) { out.push(id); continue; }
    if (done.has(g)) continue;
    done.add(g);
    for (const x of today) if (groupOf(x) === g) out.push(x);
  }
  return out;
}

// Pose les groupes trouvés sur les onglets encore là, regroupe le jour, et retient de quoi défaire.
function apply(w, space, ids, groups) {
  const tabs = w.data.tabs;
  const before = { today: space.today.slice(), groups: Object.fromEntries(space.today.map((id) => [id, tabs[id] && tabs[id].group])) };
  const name = new Map();
  for (const g of groups) for (const i of g.items) name.set(ids[i], g.name);
  for (const id of ids) {
    if (!tabs[id] || !space.today.includes(id)) continue;
    if (name.has(id)) tabs[id].group = name.get(id); else delete tabs[id].group;
  }
  space.today = gather(space.today, (id) => tabs[id] && tabs[id].group);
  const after = { today: space.today.slice(), groups: Object.fromEntries(space.today.map((id) => [id, tabs[id] && tabs[id].group])) };
  const put = (snap) => {
    const now = new Set(space.today);
    space.today = snap.today.filter((id) => now.has(id)).concat(space.today.filter((id) => !snap.today.includes(id)));
    for (const id of space.today) if (tabs[id]) { if (snap.groups[id]) tabs[id].group = snap.groups[id]; else delete tabs[id].group; }
    w.changed();
  };
  w.record('undo.tidy', () => put(before), () => put(after));
  w.changed();
}

const busy = new WeakSet();

// Range les onglets du jour de l'Espace affiché. `auto` : rangement automatique (aucun message).
// Renvoie 'busy', 'none' ou le nombre de groupes formés.
async function tidy(w, { auto = false } = {}) {
  if (!w || w.win.isDestroyed() || busy.has(w)) return 'busy';
  const space = w.space;
  const ids = space.today.filter((id) => web(w.data.tabs[id]));
  if (ids.length < 2) { if (!auto) w.toast(t('tidy.nothing')); return 'none'; }
  busy.add(w);
  w.tidying = true;
  w.changed();
  try {
    const list = ids.map((id) => ({ title: shownTitle(w.data.tabs[id]) || hostOf(w.data.tabs[id].url), host: hostOf(w.data.tabs[id].url) }));
    let groups = null;
    if (await ai.available()) { try { groups = await ai.group(list); } catch { groups = null; } }
    if (!groups) groups = byHost(list);
    groups = groups.filter((g) => g.items.length >= 2);
    if (w.win.isDestroyed()) return 'busy';
    if (!groups.length) { if (!auto) w.toast(t('tidy.nothing')); return 'none'; }
    apply(w, space, ids, groups);
    if (!auto) w.toast(t('tidy.done', { n: groups.length }));
    return groups.length;
  } finally {
    busy.delete(w);
    w.tidying = false;
    if (!w.win.isDestroyed()) w.changed();
  }
}

// Rangement automatique (réglage `tidyAuto`) : quand les onglets hors groupe s'accumulent.
function maybeAuto(w) {
  if (!w || w.incognito || store.state.settings.tidyAuto !== true || busy.has(w)) return;
  const loose = w.space.today.filter((id) => web(w.data.tabs[id]) && !w.data.tabs[id].group).length;
  if (loose < AUTO_LOOSE || Date.now() - (w.tidiedAt || 0) < AUTO_REST) return;
  clearTimeout(w.tidyTimer);
  w.tidyTimer = setTimeout(() => {
    if (w.win.isDestroyed()) return;
    w.tidiedAt = Date.now();
    tidy(w, { auto: true }).catch(() => {});
  }, AUTO_DELAY);
}

// Retire un onglet de son groupe (menu de l'onglet).
function ungroup(w, id) {
  const tab = w.data.tabs[id];
  if (!tab || !tab.group) return;
  const was = tab.group;
  delete tab.group;
  w.record('undo.ungroup', () => { tab.group = was; w.changed(); }, () => { delete tab.group; w.changed(); });
  w.changed();
}

// --- Noms courts --------------------------------------------------------------------------
const queue = new Map(); // id d'onglet -> { w, tab }
let labelTimer = null;

// Une page a fini de charger : son titre long recevra un nom court (réglage `tabLabels`).
function labelSoon(w, tab) {
  if (!w || w.incognito || !web(tab) || store.state.settings.tabLabels === false || !ai.present()) return;
  if (tab.customTitle || !tab.title || tab.title.length < LABEL_MIN || tab.aiTitleFor === tab.title) return;
  queue.set(tab.id, { w, tab });
  clearTimeout(labelTimer);
  labelTimer = setTimeout(flushLabels, LABEL_DELAY);
}

async function flushLabels() {
  labelTimer = null;
  if (!queue.size || !(await ai.available())) { queue.clear(); return; }
  const batch = [...queue.values()].slice(0, LABEL_BATCH);
  for (const { tab } of batch) queue.delete(tab.id);
  const titles = batch.map(({ tab }) => tab.title);
  let labels = null;
  try { labels = await ai.label(batch.map(({ tab }) => ({ title: tab.title, host: hostOf(tab.url) }))); } catch { labels = null; }
  const touched = new Set();
  batch.forEach(({ w, tab }, i) => {
    const label = labels && labels[i];
    // Le titre a pu changer pendant la question : ce nom ne vaut alors plus rien.
    if (!label || tab.title !== titles[i] || label.length >= tab.title.length) { tab.aiTitleFor = titles[i]; return; }
    tab.aiTitle = label;
    tab.aiTitleFor = titles[i];
    touched.add(w);
  });
  for (const w of touched) if (!w.win.isDestroyed()) w.changed();
  if (queue.size) labelTimer = setTimeout(flushLabels, 200);
}

// --- Couleurs des groupes (Dia) -------------------------------------------------------------
// Pastels stables : dérivés du site dominant ou de la couleur de thème des pages, sinon du nom.
// Pas de teintes Chrome « blue/pink » brutes : des fonds lisibles sur les thèmes clair et sombre.
const GROUP_PALETTE = [
  { c: '#e8b84a', h: '#f6e7b8', t: '#7a4e10' }, // gold
  { c: '#e88a9a', h: '#f7d5dc', t: '#8a2a3c' }, // rose
  { c: '#7ab3e8', h: '#d4e6f7', t: '#1e4f7a' }, // blue
  { c: '#7bc4a0', h: '#d5efe4', t: '#1f5c42' }, // green
  { c: '#c4a0e8', h: '#e8daf7', t: '#5a2f7a' }, // purple
  { c: '#e8a06a', h: '#f7dfc8', t: '#8a4520' }, // orange
  { c: '#6bc4c8', h: '#d0eef0', t: '#1a5c60' }, // cyan
  { c: '#a8b07a', h: '#e6e9d0', t: '#4a5220' }, // olive
];

// Teintes de marques courantes (hôte sans www.) → pastels du même esprit que la palette.
const HOST_TONE = {
  'github.com': 4, 'gist.github.com': 4,
  'gitlab.com': 5,
  'google.com': 2, 'docs.google.com': 2, 'drive.google.com': 2, 'mail.google.com': 2, 'calendar.google.com': 2,
  'youtube.com': 5, 'youtu.be': 5,
  'twitter.com': 2, 'x.com': 2,
  'facebook.com': 2, 'instagram.com': 1, 'linkedin.com': 2,
  'notion.so': 7, 'figma.com': 1, 'slack.com': 1,
  'apple.com': 7, 'developer.apple.com': 2,
  'stackoverflow.com': 5, 'stackexchange.com': 5,
  'reddit.com': 5, 'netflix.com': 1, 'spotify.com': 3,
  'amazon.com': 5, 'booking.com': 2, 'airbnb.com': 1,
  'vercel.com': 7, 'linear.app': 4,
};

function hashTone(s) {
  let h = 0;
  const str = String(s || '');
  for (let i = 0; i < str.length; i++) h = ((h * 33) + str.charCodeAt(i)) >>> 0;
  return GROUP_PALETTE[h % GROUP_PALETTE.length];
}

function parseHex(hex) {
  const m = typeof hex === 'string' ? /^#([0-9a-f]{6})$/i.exec(hex) : null;
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return { r: (n >> 16) & 255, g: (n >> 8) & 255, b: n & 255 };
}

function rgbToHsl(r, g, b) {
  r /= 255; g /= 255; b /= 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b);
  const l = (max + min) / 2;
  if (max === min) return { h: 0, s: 0, l };
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h = 0;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return { h, s, l };
}

function hslToHex(h, s, l) {
  const hue = (p, q, t) => {
    let x = t;
    if (x < 0) x += 1;
    if (x > 1) x -= 1;
    if (x < 1 / 6) return p + (q - p) * 6 * x;
    if (x < 1 / 2) return q;
    if (x < 2 / 3) return p + (q - p) * (2 / 3 - x) * 6;
    return p;
  };
  let r; let g; let b;
  if (s === 0) r = g = b = l;
  else {
    const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
    const p = 2 * l - q;
    r = hue(p, q, h + 1 / 3);
    g = hue(p, q, h);
    b = hue(p, q, h - 1 / 3);
  }
  const hex = (v) => Math.round(v * 255).toString(16).padStart(2, '0');
  return `#${hex(r)}${hex(g)}${hex(b)}`;
}

// Une couleur de page (#rrggbb) → pastel d'en-tête + texte plus sombre + fond très clair.
function pastelize(hex) {
  const rgb = parseHex(hex);
  if (!rgb) return null;
  const { h, s } = rgbToHsl(rgb.r, rgb.g, rgb.b);
  const sat = Math.min(0.55, Math.max(0.28, s || 0.4));
  return {
    c: hslToHex(h, sat, 0.58),
    h: hslToHex(h, Math.min(0.45, sat), 0.86),
    t: hslToHex(h, Math.min(0.65, sat + 0.15), 0.28),
  };
}

function hostKey(host) {
  const h = String(host || '').replace(/^www\./, '').toLowerCase();
  if (!h) return '';
  if (HOST_TONE[h] !== undefined) return h;
  const parts = h.split('.');
  if (parts.length > 2) {
    const base = parts.slice(-2).join('.');
    if (HOST_TONE[base] !== undefined) return base;
  }
  return h;
}

// Tone d'un groupe : { c, h, t, css } — `css` est la valeur posée en --group-c (couleur d'accent).
function groupTone(name, { hosts = [], themes = [] } = {}) {
  const counts = new Map();
  for (const raw of hosts) {
    const k = hostKey(raw);
    if (!k) continue;
    counts.set(k, (counts.get(k) || 0) + 1);
  }
  let top = ''; let n = 0;
  for (const [k, v] of counts) if (v > n) { top = k; n = v; }
  if (top && HOST_TONE[top] !== undefined) {
    const tone = GROUP_PALETTE[HOST_TONE[top]];
    return { ...tone, css: tone.c };
  }
  for (const th of themes) {
    const tone = pastelize(th);
    if (tone) return { ...tone, css: tone.c };
  }
  const tone = hashTone(name);
  return { ...tone, css: tone.c };
}

// Marque les suites d'onglets d'un même groupe (≥ 2) pour la barre : en-tête, couleur, ouvert/replié.
function decorateGroups(rows, collapsed = []) {
  const closed = new Set(Array.isArray(collapsed) ? collapsed : []);
  let i = 0;
  while (i < rows.length) {
    const g = rows[i].group;
    if (!g) { i += 1; continue; }
    let j = i + 1;
    while (j < rows.length && rows[j].group === g) j += 1;
    if (j - i < 2) { i = j; continue; }
    const run = rows.slice(i, j);
    const tone = groupTone(g, {
      hosts: run.map((r) => { try { return new URL(r.url || '').hostname; } catch { return ''; } }),
      themes: run.map((r) => r.themeColor).filter(Boolean),
    });
    const open = !closed.has(g);
    run.forEach((r, k) => {
      r.inGroup = g;
      r.groupColor = tone.css;
      r.groupHeader = tone.h;
      r.groupText = tone.t;
      r.groupOpen = open;
      if (k === 0) r.groupStart = g;
      if (k === run.length - 1) r.groupEnd = true;
    });
    i = j;
  }
  return rows;
}

module.exports = {
  tidy, maybeAuto, ungroup, labelSoon, shownTitle, byHost, siteName, gather, AUTO_LOOSE,
  groupTone, decorateGroups, pastelize, GROUP_PALETTE, HOST_TONE,
};
