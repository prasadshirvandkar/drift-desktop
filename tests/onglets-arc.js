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

  server.close();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
