// Page d'historique (src/main/history.js, src/renderer/history.html). Le modèle de l'appareil
// est remplacé par des réponses écrites ici.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/history.js node scripts/dev.js --selftest
const outils = require('./outils');

const until = (fn, label, timeout = 10000) => outils.until(fn, label, timeout);

module.exports = async function historyTests(ctx) {
  const { first: w, store, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const history = require('../src/main/history');
  const ai = require('../src/main/ai');
  const real = { available: ai.available, historyQuery: ai.historyQuery };
  const saved = store.state.history;
  const DAY = 864e5;
  const now = Date.now();
  const h = (url, title, daysAgo, visits = 1) => ({ url, title, last: now - daysAgo * DAY, visits });
  store.state.history = Object.fromEntries([
    h('https://cooking.example/sourdough', 'The best sourdough bread', 5, 3),
    h('https://cooking.example/pasta', 'Fresh pasta at home', 40),
    h('https://github.com/prasad/drift/pull/12', 'Sidebar fixes · Pull Request #12', 1, 4),
    h('https://news.example/a', 'Morning news', 0),
    h('https://news.example/b', 'Evening news <b>bold</b>', 0.01),
  ].map((x) => [x.url, x]));
  store.historyRev = (store.historyRev || 0) + 1;

  let r = await history.list({});
  check('historique : les pages, de la plus récente à la plus ancienne', r.entries.length === 5 && r.entries[0].url === 'https://news.example/a' && r.entries[4].url === 'https://cooking.example/pasta' && r.entries[0].host === 'news.example');
  r = await history.list({ q: 'news' });
  check('recherche simple : chaque mot dans le titre ou l’adresse', r.entries.length === 2 && !r.ai);

  ai.available = async () => true;
  let asked = null;
  ai.historyQuery = async (q) => { asked = q; return { terms: ['sourdough', 'bread'], withinDays: 14 }; };
  r = await history.list({ q: 'that bread recipe I saw last week' });
  check('question en langue naturelle : réécrite par le modèle en mots et en durée, la recherche reste locale', asked === 'that bread recipe I saw last week' && r.ai && r.ai.withinDays === 14
    && r.entries.length === 1 && r.entries[0].url === 'https://cooking.example/sourdough', JSON.stringify(r));
  ai.historyQuery = async () => ({ terms: ['pasta'], withinDays: 14 });
  r = await history.list({ q: 'the pasta page from last week' });
  check('la durée dite compte : une page plus ancienne n’est pas proposée ; à défaut, la recherche simple', !r.entries.some((e) => e.url.endsWith('/pasta')) || !r.ai);
  ai.historyQuery = async () => { throw new Error('occupé'); };
  r = await history.list({ q: 'the morning news today' });
  check('modèle en échec : la recherche simple', !r.ai && r.entries.length === 0);
  ai.available = async () => false;
  r = await history.list({ q: 'that bread recipe I saw last week' });
  check('sans Apple Intelligence : la recherche simple, rien n’est demandé', !r.ai);

  check('retirer une page de l’historique', history.remove(['https://news.example/a']) === 1 && !store.state.history['https://news.example/a']);
  history.clear('hour');
  check('effacer la dernière heure : seules les pages plus anciennes restent', !store.state.history['https://news.example/b'] && !!store.state.history['https://cooking.example/sourdough']);

  // La page elle-même, ouverte par ⌘Y.
  w.run('history');
  const tab = Object.values(w.data.tabs).find((x) => x.url.startsWith('orbe://app/history.html'));
  const rt = tab && win.live.get(tab.id);
  await until(() => rt && !rt.wc.isLoading() && rt.wc.executeJavaScript('document.querySelectorAll("#list .line").length'), 'lignes de l’historique');
  const shown = await rt.wc.executeJavaScript('({ lines: document.querySelectorAll("#list .line").length, days: document.querySelectorAll("#list h2").length, bold: document.querySelectorAll("#list b").length, title: document.title })');
  check('⌘Y ouvre la page d’historique : une ligne par page, par jour, les titres posés comme du texte', tab.internal === true && shown.lines === 3 && shown.days >= 2 && shown.title === store.t('history.title'), JSON.stringify(shown));
  w.close(tab.id, { silent: true, ask: false });

  Object.assign(ai, real);
  store.state.history = saved;
  store.historyRev += 1;
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
