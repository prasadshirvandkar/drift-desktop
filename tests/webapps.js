// Sites installés comme apps (src/main/webapps.js). Les lanceurs vont dans un dossier temporaire.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/webapps.js node scripts/dev.js --selftest
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { until } = require('./outils');

module.exports = async function webappTests(ctx) {
  const { first: w, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const apps = require('../src/main/webapps');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-apps-'));
  apps.hooks.dir = dir;
  const opened = [];
  apps.hooks.open = (url) => opened.push(url);

  // Une icône 64×64 (PNG fabriqué), annoncée comme apple-touch-icon.
  const png = require('electron').nativeImage.createFromDataURL('data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==').resize({ width: 64, height: 64 }).toPNG();
  const server = http.createServer((req, res) => {
    if (req.url === '/icon.png') { res.setHeader('content-type', 'image/png'); return res.end(png); }
    res.setHeader('content-type', 'text/html; charset=utf-8');
    res.end('<!doctype html><title>Notes / Essai</title><link rel="apple-touch-icon" href="/icon.png"><a id="out" href="http://localhost:1/ailleurs">ailleurs</a>');
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://127.0.0.1:${server.address().port}/`;
  const tab = w.newTab(url);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getTitle() === 'Notes / Essai', 'page à installer');
  const wc = win.live.get(tab.id).wc;

  const e = await apps.install({ name: wc.getTitle(), url, wc, profile: 'default' });
  const contents = e && path.join(e.bundle, 'Contents');
  const plist = contents ? fs.readFileSync(path.join(contents, 'Info.plist'), 'utf8') : '';
  const script = contents ? fs.readFileSync(path.join(contents, 'MacOS', 'launch'), 'utf8') : '';
  check('installation : un lanceur « Notes Essai.app » avec son icône, qui ouvre Drift avec --drift-app',
    e && path.basename(e.bundle) === 'Notes Essai.app' && plist.includes('<key>CFBundleExecutable</key><string>launch</string>') && fs.existsSync(path.join(contents, 'Resources', 'app.icns'))
      && script.includes(`--drift-app=${e.id}`) && (fs.statSync(path.join(contents, 'MacOS', 'launch')).mode & 0o111) !== 0, JSON.stringify({ e, script }));
  check('lancement : --drift-app est reconnu parmi les arguments', apps.fromArgv(['/x/Drift', `--drift-app=${e.id}`]) === e.id && apps.fromArgv(['/x/Drift', 'https://a.fr']) === '');

  const aw = apps.open(e.id);
  await until(() => !aw.webContents.isLoading() && aw.webContents.getURL() === url, 'fenêtre de l’app');
  check('l’app s’ouvre dans sa propre fenêtre, avec la session du profil ; rouverte, c’est la même', apps.open(e.id) === aw && aw.webContents.session === w.sessionFor());
  await aw.webContents.executeJavaScript('document.getElementById("out").click(); 1', true);
  await until(() => opened.length === 1, 'lien vers un autre site');
  check('un lien vers un autre site s’ouvre dans Drift, l’app reste sur son site', opened[0].startsWith('http://localhost:1/') && aw.webContents.getURL() === url);

  fs.rmSync(e.bundle, { recursive: true, force: true });
  aw.close();
  await until(() => !apps.windows.has(e.id), 'fenêtre fermée');
  check('lanceur mis à la Corbeille : l’app est oubliée', apps.open(e.id) === null && !apps.load().some((x) => x.id === e.id));

  w.close(tab.id, { silent: true, ask: false });
  server.close();
  apps.hooks.dir = apps.hooks.open = null;
  fs.rmSync(dir, { recursive: true, force: true });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
