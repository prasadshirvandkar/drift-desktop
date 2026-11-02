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

module.exports = { tidy, maybeAuto, ungroup, labelSoon, shownTitle, byHost, siteName, gather, AUTO_LOOSE };
