// « Oublier ce site » (src/main/forget.js).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/forget.js node scripts/dev.js --selftest
const http = require('http');
const { until } = require('./outils');

module.exports = async function forgetTests(ctx) {
  const { first: w, win, store } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const forget = require('../src/main/forget');
  const permissions = require('../src/main/permissions');
  const server = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>Site</title><script>localStorage.setItem("k", "v")</script>ok'); });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const port = server.address().port;
  const site = `oubli.localhost`;
  const url = `http://www.${site}:${port}/compte`;
  const ses = w.sessionFor();
  await ses.cookies.set({ url: `http://www.${site}:${port}/`, name: 'session', value: '1' });
  await ses.cookies.set({ url: `http://abo.${site}:${port}/`, name: 'abo', value: '1' });
  await ses.cookies.set({ url: `http://autre.localhost:${port}/`, name: 'garde', value: '1' });
  const tab = w.newTab(url);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getURL() === url, 'page du site');
  const wc = win.live.get(tab.id).wc;
  const origin = new URL(url).origin;
  permissions.set(ses, origin, 'notifications', true);
  store.visit(`http://abo.${site}:${port}/x`, 'Abo', '');
  store.visit(`http://autre.localhost:${port}/y`, 'Autre', '');

  forget.hooks.confirm = async () => 1;
  check('« Annuler » : rien n’est effacé', (await forget.forgetActive(w)) === null && (await ses.cookies.get({ name: 'session' })).length === 1);
  forget.hooks.confirm = async () => 0;
  const done = await forget.forgetActive(w);
  const left = (await ses.cookies.get({})).map((c) => c.name);
  check('« Oublier » : les cookies du site et de ses sous-domaines partent, ceux d’un autre site restent',
    done && done.site === site && !left.includes('session') && !left.includes('abo') && left.includes('garde'), JSON.stringify({ done, left }));
  await until(() => !wc.isLoading(), 'rechargement');
  // (La page affichée, rechargée, revient dans l'historique : on y est encore.)
  check('autorisations et historique du site effacés, ceux d’un autre site gardés',
    permissions.get(ses, origin, 'notifications') === undefined && !store.state.history[`http://abo.${site}:${port}/x`] && !!store.state.history[`http://autre.localhost:${port}/y`]);

  forget.hooks.confirm = null;
  w.close(tab.id, { silent: true, ask: false });
  await ses.cookies.remove(`http://autre.localhost:${port}/`, 'garde');
  server.close();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
