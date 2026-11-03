// Gestes d'onglets repris d'Arc : ⌘W, déplacement de plusieurs onglets, chargement, Espaces.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/onglets-arc.js node scripts/dev.js --selftest
const http = require('http');
const { until, sleep } = require('./outils');

module.exports = async function arcTabTests(ctx) {
  const { first: w, win, OrbeWindow } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const server = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end(`<!doctype html><title>${req.url}</title>${req.url}`); });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = (n) => `http://127.0.0.1:${server.address().port}/${n}`;
  const open = async (n) => {
    const t = w.newTab(url(n));
    await until(() => win.live.get(t.id) && !win.live.get(t.id).loading, 'onglet ' + n);
    return t.id;
  };

  // --- ⌘W : l'onglet affiché juste avant, s'il est chargé ; sinon le voisin ---
  const A = await open('a');
  const B = await open('b');
  const C = await open('c');
  const D = await open('d');
  const space = w.space;
  space.today.splice(0, space.today.length, ...[A, B, C, D, ...space.today.filter((x) => ![A, B, C, D].includes(x))]);
  w.activate(B);
  await sleep(20);
  w.activate(D);
  w.close(D);
  check('⌘W : retour à l’onglet affiché juste avant (B), pas au voisin (C)', w.activeId === B, String([w.activeId, B, C]));
  // Aujourd'hui : A B C E. On affiche E, puis C, puis A ; C (affiché juste avant) s'endort :
  // ⌘W sur A donne le voisin B, et non E (le plus récent des onglets encore chargés).
  const E = await open('e');
  space.today.splice(space.today.indexOf(E), 1);
  space.today.splice(space.today.indexOf(C) + 1, 0, E);
  w.activate(E);
  await sleep(20);
  w.activate(C);
  await sleep(20);
  w.activate(A);
  OrbeWindow.destroyView(C);
  w.close(A);
  check('… s’il n’est plus chargé, le voisin dans Aujourd’hui', w.activeId === B, String([w.activeId, B, E]));
  for (const id of [B, C, E]) if (w.data.tabs[id]) w.close(id, { silent: true, ask: false });
  w.layout();

  // --- Chargement : fond transparent (celui de la fenêtre) jusqu'à la couleur de la page ---
  const slow = http.createServer((req, res) => {
    res.setHeader('content-type', 'text/html');
    if (req.url === '/sombre') return res.end('<!doctype html><title>Sombre</title><body style="background:#202020">x');
    res.write('<!doctype html><title>Lente</title>');
    setTimeout(() => res.end('<p>contenu</p>'), 600);
  });
  await new Promise((r) => slow.listen(0, '127.0.0.1', r));
  const L = await open('a');
  const lrt = win.live.get(L);
  const colors = [];
  const set0 = lrt.view.setBackgroundColor.bind(lrt.view);
  lrt.view.setBackgroundColor = (c) => { colors.push(c); set0(c); };
  lrt.wc.loadURL(`http://127.0.0.1:${slow.address().port}/lente`).catch(() => {});
  await until(() => !lrt.wc.isLoading() && colors.includes('#ffffff'), 'page lente chargée');
  check('page sans fond : transparente pendant le chargement, blanche une fois prête', colors[0] === '#00000000' && colors.includes('#ffffff') && colors.indexOf('#ffffff') > 0, JSON.stringify(colors));
  colors.length = 0;
  lrt.wc.loadURL(`http://127.0.0.1:${slow.address().port}/sombre`).catch(() => {});
  await until(() => !lrt.wc.isLoading() && colors.length >= 2, 'page sombre chargée');
  check('page sombre : transparente, puis sa propre couleur (jamais de blanc)', colors[0] === '#00000000' && colors[colors.length - 1] === '#202020' && !colors.includes('#ffffff'), JSON.stringify(colors));
  w.close(L, { silent: true, ask: false });
  slow.close();

  // --- Plusieurs onglets choisis, emmenés dans un autre Espace (sur son icône, ou dans sa liste) ---
  const home = w.space;
  let made = null;
  let other = w.data.spaces.find((s) => s !== home);
  if (!other) { made = other = ctx.store.makeSpace('Essai', '🧪', '#55606e'); other.profileId = home.profileId; w.data.spaces.push(other); }
  const P = await open('p');
  const Q = await open('q');
  const R = await open('r');
  const order = home.today.filter((id) => [P, Q, R].includes(id)); // l'ordre de la barre latérale
  w.handle('moveToSpace', { ids: [P, Q, R], spaceId: other.id });
  check('sélection lâchée sur l’icône d’un autre Espace : les trois onglets y vont, dans leur ordre', [P, Q, R].every((id) => other.today.includes(id)) && ![P, Q, R].some((id) => home.today.includes(id))
    && other.today.filter((id) => [P, Q, R].includes(id)).join() === order.join(), JSON.stringify(other.today.map((id) => ({ [P]: 'P', [Q]: 'Q', [R]: 'R' })[id] || id)));
  // Retour : on affiche l'Espace d'origine, et la sélection (restée dans l'autre) est lâchée dans sa liste.
  w.switchSpace ? w.switchSpace(home.id) : w.handle('switchSpace', home.id);
  await sleep(50);
  w.handle('move', { ids: [P, Q, R], to: 'today', index: 0 });
  check('sans dire d’où ils viennent, des onglets d’un autre Espace ne bougent pas', [P, Q, R].every((id) => other.today.includes(id)));
  w.handle('move', { ids: [P, Q, R], to: 'today', index: 0, fromSpace: other.id });
  check('sélection lâchée dans la liste de l’Espace affiché (venue de l’autre) : les trois onglets la rejoignent', [P, Q, R].every((id) => home.today.includes(id)) && ![P, Q, R].some((id) => other.today.includes(id)), JSON.stringify({ home: home.today, other: other.today }));
  for (const id of [P, Q, R]) if (w.data.tabs[id]) w.close(id, { silent: true, ask: false });

  // --- Maj + molette au-dessus de la barre latérale : un cran, un Espace ---
  const ui = (js) => w.ui.webContents.executeJavaScript(js);
  const spaceOrder = w.data.spaces.filter((sp) => !sp.profileId || sp.profileId === home.profileId);
  const idx = () => spaceOrder.indexOf(w.space);
  w.switchSpace(home.id);
  await until(() => w.space === home, 'premier Espace');
  await sleep(400);
  const notch = (dy, shift = true) => ui(`document.getElementById('sidebar').dispatchEvent(new WheelEvent('wheel', { deltaX: ${shift ? dy : 0}, deltaY: ${shift ? 0 : dy}, shiftKey: ${shift}, bubbles: true, cancelable: true })); 1`);
  const start = idx();
  await notch(100);
  await until(() => idx() === start + 1, 'Espace suivant');
  await sleep(320);
  await notch(-100);
  await until(() => idx() === start, 'Espace précédent');
  check('Maj + molette : un cran vers le bas, l’Espace suivant ; vers le haut, le précédent', idx() === start);
  await sleep(320);
  for (let i = 0; i < 6; i++) await notch(100); // une molette lancée : un seul pas par quart de seconde
  await sleep(150);
  check('une molette lancée vite ne fait qu’un pas à la fois', idx() === start + 1, String([idx(), start]));
  w.switchSpace(home.id);
  if (made) w.data.spaces.splice(w.data.spaces.indexOf(made), 1);

  server.close();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
