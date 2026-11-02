// Page d'historique (src/renderer/history.html) : les pages visitées, par jour, avec une
// recherche. Une question en langue naturelle (« la recette de pain vue la semaine dernière »)
// est réécrite par l'IA de l'appareil en mots à chercher et en durée (src/main/ai.js) ; la
// recherche elle-même se fait ici, dans l'historique, que le modèle ne voit jamais.
const { store } = require('./store');
const ai = require('./ai');

const PAGE = 200; // lignes par envoi
const DAY = 864e5;

const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const hostOf = (url) => { try { return new URL(url).hostname.replace(/^www\./, ''); } catch { return ''; } };
const row = (h) => ({ url: h.url, title: String(h.title || '').slice(0, 300), host: hostOf(h.url), last: h.last || 0, visits: h.visits || 1, favicon: typeof h.favicon === 'string' && h.favicon.length < 4096 ? h.favicon : '' });
const entries = () => Object.values(store.state.history || {}).filter((h) => h && /^https?:/i.test(h.url || ''));

// Une question plutôt qu'une recherche : plusieurs mots, dont un qui ne cherche rien en soi.
const NATURAL = /\b(that|the|a|i|my|which|what|where|last|yesterday|week|month|ago|about|from|ce|cette|la|le|que|qui|hier|semaine|mois|dernier|dernière)\b/i;
const isQuestion = (q) => q.trim().split(/\s+/).length >= 3 && NATURAL.test(q);

// Recherche simple : chaque mot doit paraître dans le titre ou l'adresse.
function plain(q, list) {
  const words = norm(q).split(/\s+/).filter(Boolean);
  return list.filter((h) => { const hay = norm(h.title) + ' ' + norm(h.url); return words.every((w) => hay.includes(w)); })
    .sort((a, b) => (b.last || 0) - (a.last || 0));
}

// Recherche guidée par le modèle : les pages qui contiennent le plus de ses mots, dans la durée dite.
function guided({ terms, withinDays }, list) {
  const since = withinDays ? Date.now() - withinDays * DAY : 0;
  const words = terms.map(norm);
  return list.map((h) => {
    if ((h.last || 0) < since) return null;
    const hay = norm(h.title) + ' ' + norm(h.url);
    const hits = words.filter((w) => hay.includes(w)).length;
    return hits ? { h, hits } : null;
  }).filter(Boolean).sort((a, b) => b.hits - a.hits || (b.h.last || 0) - (a.h.last || 0)).map((x) => x.h);
}

// { q, before } → { entries, more, ai: { terms, withinDays } | null }
async function list({ q = '', before = 0 } = {}) {
  q = String(q || '').slice(0, 300);
  let all = entries();
  let used = null;
  if (q.trim()) {
    let found = null;
    if (isQuestion(q) && (await ai.available())) {
      try { used = await ai.historyQuery(q); found = used.terms.length ? guided(used, all) : null; } catch { used = null; }
    }
    // Rien trouvé par le modèle, ou pas de modèle : la recherche simple, toujours.
    if (!found || !found.length) { found = plain(q, all); if (used && !found.length) used = null; }
    all = found;
  } else {
    all.sort((a, b) => (b.last || 0) - (a.last || 0));
  }
  const start = before ? all.findIndex((h) => (h.last || 0) < before) : 0;
  const slice = start < 0 ? [] : all.slice(start, start + PAGE);
  return { entries: slice.map(row), more: start >= 0 && all.length > start + PAGE, ai: used && used.terms.length ? used : null };
}

// Supprime une page de l'historique (et de l'archive, et des sauvegardes) : palette.js le fait déjà.
function remove(urls) {
  const forget = require('./palette').forget;
  let n = 0;
  for (const url of (Array.isArray(urls) ? urls : []).slice(0, 500)) if (typeof url === 'string' && forget({ url, deletable: true })) n += 1;
  return n;
}

// Efface la dernière heure, le dernier jour, la dernière semaine, ou tout.
function clear(range) {
  const span = { hour: 36e5, day: DAY, week: 7 * DAY }[range];
  if (range === 'all') {
    store.state.history = {};
    store.historyCount = 0;
    store.saveHistory(true);
    require('./backups').forget({ historyAll: true });
    return true;
  }
  if (!span) return false;
  const since = Date.now() - span;
  return remove(entries().filter((h) => (h.last || 0) >= since).map((h) => h.url)) >= 0;
}

async function action(name, a, w) {
  switch (name) {
    case 'history:list': return list(a || {});
    case 'history:remove': return remove(a);
    case 'history:clear': return clear(String(a || ''));
    case 'history:open': {
      const url = a && typeof a.url === 'string' && /^https?:\/\//i.test(a.url) ? a.url : '';
      if (url && w) w.newTab(url, { background: !!a.background });
      return !!url;
    }
    case 'history:ai': return ai.available();
    default: return undefined;
  }
}

module.exports = { action, list, remove, clear, isQuestion, plain, guided };
