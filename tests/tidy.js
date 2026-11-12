// Rangement des onglets du jour et noms courts (src/main/tidy.js). Le modèle de l'appareil
// est remplacé par des réponses écrites ici : l'essai ne dépend ni d'Apple Intelligence ni du temps
// qu'il met (il est essayé à part, native/ai.swift).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/tidy.js node scripts/dev.js --selftest
const http = require('http');
const outils = require('./outils');

const { sleep } = outils;
const until = (fn, label, timeout = 10000) => outils.until(fn, label, timeout);

module.exports = async function tidyTests(ctx) {
  const { first: w, store, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const T = (k, v) => store.t(k, null, v);
  const tidy = require('../src/main/tidy');
  const ai = require('../src/main/ai');
  const real = { available: ai.available, group: ai.group, label: ai.label, present: ai.present };
  const settings0 = { tidyAuto: store.state.settings.tidyAuto, tabLabels: store.state.settings.tabLabels };
  const server = http.createServer((req, res) => {
    const title = decodeURIComponent((req.url.split('?t=')[1] || 'Page').replace(/\+/g, ' '));
    res.setHeader('content-type', 'text/html; charset=utf-8');
    res.end(`<title>${title.replace(/</g, '')}</title><p>${req.url}</p>`);
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const port = server.address().port;
  const at = (host, title) => `http://${host}:${port}/p?t=${encodeURIComponent(title)}`;
  const d = w.data;
  const space = w.space;
  const today0 = space.today.slice();
  const opened = [];
  const open = async (url, title) => {
    const tab = w.newTab(url, { background: true });
    opened.push(tab.id);
    await until(() => d.tabs[tab.id].title === title, 'titre de ' + title);
    return tab;
  };
  const vm = () => { let p = null; const send = w.ui.webContents.send.bind(w.ui.webContents); w.ui.webContents.send = (ch, payload) => { if (ch === 'state') p = payload; return send(ch, payload); }; w.sendState(); w.ui.webContents.send = send; return p; };
  const mine = () => space.today.filter((id) => opened.includes(id));

  store.state.settings.tabLabels = false; // les noms courts sont essayés plus bas
  space.today = [];
  const a1 = await open(at('127.0.0.1', 'Swift Concurrency - Apple Developer'), 'Swift Concurrency - Apple Developer');
  const b1 = await open(at('localhost', 'Flights to Lisbon - Google Flights'), 'Flights to Lisbon - Google Flights');
  const a2 = await open(at('127.0.0.1', 'async/await in Swift - Stack Overflow'), 'async/await in Swift - Stack Overflow');
  const b2 = await open(at('localhost', 'Hotels in Lisbon - Booking'), 'Hotels in Lisbon - Booking');
  const lone = await open(at('localhost', 'Lisbon guide'), 'Lisbon guide');

  // --- Sans Apple Intelligence : par site ---------------------------------------------------------
  ai.available = async () => false;
  const before = space.today.slice();
  const nByHost = await tidy.tidy(w);
  const groupsOf = () => mine().map((id) => d.tabs[id].group || '-');
  check('sans Apple Intelligence : « Ranger » regroupe les onglets d’un même site, sous le nom du site', nByHost === 2
    && d.tabs[a1.id].group === d.tabs[a2.id].group && d.tabs[b1.id].group === d.tabs[lone.id].group && d.tabs[a1.id].group !== d.tabs[b1.id].group, JSON.stringify(groupsOf()));
  const order = mine();
  // Chaque groupe occupe une suite de places sans trou.
  const consecutive = (g) => { const at = order.map((id, i) => (d.tabs[id].group === g ? i : -1)).filter((i) => i >= 0); return at.length >= 2 && at[at.length - 1] - at[0] === at.length - 1; };
  check('les onglets d’un groupe se suivent dans le jour', consecutive(d.tabs[a1.id].group) && consecutive(d.tabs[b1.id].group), JSON.stringify(order.map((id) => d.tabs[id].title.slice(0, 8))));
  let p = vm();
  const starts = p.today.filter((r) => r.groupStart).map((r) => r.groupStart);
  check('barre latérale : le nom du groupe au-dessus de son premier onglet, une fois par groupe', starts.length === 2 && new Set(starts).size === 2 && starts.includes(d.tabs[a1.id].group), JSON.stringify(starts));
  const colored = p.today.filter((r) => r.inGroup);
  check('barre latérale : chaque onglet de groupe porte une couleur stable et un état ouvert', colored.length >= 4
    && colored.every((r) => typeof r.groupColor === 'string' && /^#[0-9a-f]{6}$/i.test(r.groupColor) && r.groupOpen === true)
    && colored.filter((r) => r.groupEnd).length === 2, JSON.stringify(colored.map((r) => [r.groupStart || r.inGroup, r.groupColor, r.groupOpen, !!r.groupEnd])));
  const toneA = tidy.groupTone(d.tabs[a1.id].group, { hosts: ['127.0.0.1', '127.0.0.1'] });
  const toneB = tidy.groupTone(d.tabs[a1.id].group, { hosts: ['127.0.0.1'] });
  check('couleur d’un groupe : stable pour un même nom (et sites)', toneA.css === toneB.css && toneA.css === colored.find((r) => r.groupStart === d.tabs[a1.id].group).groupColor, toneA.css);
  const githubTone = tidy.groupTone('Code', { hosts: ['github.com', 'github.com'] });
  const nameTone = tidy.groupTone('Code', { hosts: [] });
  check('couleur liée au site quand c’est possible (GitHub ≠ hash du seul nom)', githubTone.css !== nameTone.css || githubTone.css === tidy.GROUP_PALETTE[tidy.HOST_TONE['github.com']].c, githubTone.css + ' / ' + nameTone.css);
  const fromTheme = tidy.pastelize('#2563eb');
  check('couleur de thème de page : pastel utilisable pour un groupe', !!fromTheme && /^#[0-9a-f]{6}$/i.test(fromTheme.h) && fromTheme.t !== fromTheme.h, JSON.stringify(fromTheme));

  // Replier / déplier un groupe (comme un dossier).
  w.toggleGroup(d.tabs[a1.id].group);
  p = vm();
  const closed = p.today.filter((r) => r.inGroup === d.tabs[a1.id].group);
  check('toggleGroup : le groupe est replié dans l’état envoyé à la barre', closed.length >= 2 && closed.every((r) => r.groupOpen === false) && Array.isArray(w.space.groupCollapsed) && w.space.groupCollapsed.includes(d.tabs[a1.id].group), JSON.stringify(w.space.groupCollapsed));
  w.toggleGroup(d.tabs[a1.id].group);
  p = vm();
  check('toggleGroup : un second clic rouvre le groupe', p.today.filter((r) => r.inGroup === d.tabs[a1.id].group).every((r) => r.groupOpen === true) && !w.space.groupCollapsed.includes(d.tabs[a1.id].group));

  w.replay('undo');
  check('⌘Z : l’ordre et les groupes d’avant reviennent', JSON.stringify(space.today) === JSON.stringify(before) && mine().every((id) => !d.tabs[id].group));
  w.replay('redo');
  check('⇧⌘Z : rangés de nouveau', mine().every((id) => !!d.tabs[id].group) || d.tabs[a1.id].group === d.tabs[a2.id].group);

  // --- Avec le modèle de l'appareil : sujets ---------------------------------------------------------
  ai.available = async () => true;
  let asked = null;
  ai.group = async (list) => { asked = list; return [{ name: 'Swift', items: [0, 2] }, { name: 'Lisbon Travel', items: [1, 3, 4] }]; };
  space.today = [a1.id, b1.id, a2.id, b2.id, lone.id];
  w.changed();
  const n = await tidy.tidy(w);
  check('avec Apple Intelligence : groupes nommés par le modèle, d’après les titres et les sites seulement', n === 2 && d.tabs[a1.id].group === 'Swift' && d.tabs[lone.id].group === 'Lisbon Travel'
    && asked.length === 5 && Object.keys(asked[0]).sort().join() === 'host,title' && asked[0].host === '127.0.0.1', JSON.stringify(asked && asked[0]));
  check('ordre : Swift ensemble, puis le voyage ensemble', JSON.stringify(space.today) === JSON.stringify([a1.id, a2.id, b1.id, b2.id, lone.id]));
  ai.group = async () => { throw new Error('modèle occupé'); };
  space.today = [a1.id, b1.id, a2.id, b2.id, lone.id];
  await tidy.tidy(w);
  check('modèle en échec : repli sur le rangement par site', d.tabs[a1.id].group === d.tabs[a2.id].group && d.tabs[a1.id].group !== 'Swift');
  ai.group = async () => [{ name: 'Tout', items: [0] }];
  for (const id of mine()) delete d.tabs[id].group;
  const none = await tidy.tidy(w);
  check('un seul onglet par groupe : rien n’est formé, un message le dit', none === 'none' && mine().every((id) => !d.tabs[id].group));

  // --- Retirer un onglet de son groupe --------------------------------------------------------------
  ai.group = async () => [{ name: 'Swift', items: [0, 2] }];
  await tidy.tidy(w);
  const menu = w.tabMenuTemplate ? w.tabMenuTemplate(a1.id) : null;
  tidy.ungroup(w, a1.id);
  check('« Retirer du groupe » : l’onglet perd son groupe, ⌘Z le lui rend', !d.tabs[a1.id].group && (w.replay('undo'), d.tabs[a1.id].group === 'Swift') && (!menu || menu.some((x) => x.label === T('tidy.ungroup'))));

  // --- Rangement automatique ---------------------------------------------------------------------
  for (const id of mine()) delete d.tabs[id].group;
  store.state.settings.tidyAuto = true;
  w.tidiedAt = 0;
  let auto = 0;
  ai.group = async (list) => { auto += 1; return [{ name: 'Auto', items: list.map((x, i) => i) }]; };
  await open(at('localhost', 'Sixth tab'), 'Sixth tab');
  await until(() => auto === 1, 'rangement automatique', 9000);
  await until(() => mine().every((id) => d.tabs[id].group === 'Auto'), 'groupes posés');
  check('réglage « Ranger automatiquement » : à six onglets hors groupe, ils sont rangés d’eux-mêmes', true);
  await open(at('localhost', 'Seventh tab'), 'Seventh tab');
  await sleep(4500);
  check('…et pas de nouveau aussitôt (deux minutes au moins entre deux rangements automatiques)', auto === 1);
  store.state.settings.tidyAuto = false;

  // --- Noms courts -------------------------------------------------------------------------------
  store.state.settings.tabLabels = true;
  ai.present = () => true;
  let labelled = null;
  ai.label = async (list) => { labelled = list; return list.map((x) => (x.title.startsWith('Le guide') ? 'Guide de Lisbonne' : x.title)); };
  const long = await open(at('localhost', 'Le guide complet pour visiter Lisbonne en trois jours | Exemple'), 'Le guide complet pour visiter Lisbonne en trois jours | Exemple');
  await until(() => d.tabs[long.id].aiTitle === 'Guide de Lisbonne', 'nom court', 8000);
  p = vm();
  check('titre long : un nom court, montré dans la barre latérale, sans changer le titre de la page', p.today.find((r) => r.id === long.id).title === 'Guide de Lisbonne' && d.tabs[long.id].title.startsWith('Le guide complet'));
  check('seuls le titre et le site partent au modèle', labelled.length >= 1 && Object.keys(labelled[0]).sort().join() === 'host,title');
  d.tabs[long.id].customTitle = 'Mon voyage';
  check('un nom donné par l’utilisateur passe devant', tidy.shownTitle(d.tabs[long.id]) === 'Mon voyage');
  delete d.tabs[long.id].customTitle;
  d.tabs[long.id].title = 'Un autre titre de page bien plus long que la limite';
  check('la page change de titre : le nom court ne vaut plus', tidy.shownTitle(d.tabs[long.id]) === 'Un autre titre de page bien plus long que la limite');
  const before2 = labelled;
  await open(at('localhost', 'Court'), 'Court');
  await sleep(2200);
  check('titre court : gardé tel quel, rien n’est demandé', labelled === before2);
  store.state.settings.tabLabels = false;
  labelled = null;
  await open(at('localhost', 'Encore un titre de page assez long pour être raccourci'), 'Encore un titre de page assez long pour être raccourci');
  await sleep(2200);
  check('réglage « Noms courts » coupé : rien n’est demandé', labelled === null);

  // --- Réglages ----------------------------------------------------------------------------------
  const prefs = require('../src/main/prefs');
  check('réglages « Ranger automatiquement » et « Noms courts » : des booléens seulement', prefs.SETTABLE.tidyAuto(true) && prefs.SETTABLE.tabLabels(false) && !prefs.SETTABLE.tidyAuto('oui') && !prefs.SETTABLE.tabLabels(1));
  check('commande « Ranger les onglets » dans la barre de commande', w.suggestLocal(T('tidy.command')).some((i) => i.command === 'tidyTabs'));

  // --- Remise en état ----------------------------------------------------------------------------
  Object.assign(ai, real);
  Object.assign(store.state.settings, settings0);
  for (const id of opened) if (d.tabs[id]) w.close(id, { silent: true, ask: false });
  space.today = today0.filter((id) => d.tabs[id]).concat(space.today.filter((id) => !today0.includes(id)));
  w.undoStack.length = 0;
  w.redoStack.length = 0;
  server.close();
  w.changed();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
