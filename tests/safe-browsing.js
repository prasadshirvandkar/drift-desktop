// Navigation sécurisée (src/main/safe-browsing.js). Pas de réseau : les listes sont fabriquées ici,
// ou lues dans DRIFT_SB_LISTS (dossier de vraies listes, pour mesurer).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/safe-browsing.js node scripts/dev.js --selftest
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { until, sleep } = require('./outils');

module.exports = async function safeBrowsingTests(ctx) {
  const { first: w, win, globalAction, store } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const sb = require('../src/main/safe-browsing');
  const sheets = require('../src/main/sheets');

  check('lignes de liste : hôtes, fichiers hosts, adresses ; jamais une plateforme entière',
    sb.hostOfLine('0.0.0.0 mal.exemple.xyz') === 'mal.exemple.xyz' && sb.hostOfLine('https://faux-login.exemple.co/x?y') === 'faux-login.exemple.co' && sb.hostOfLine('# titre') === '' && sb.hostOfLine('github.io') === '' && sb.hostOfLine('pirate.github.io') === 'pirate.github.io');

  if (process.env.DRIFT_SB_LISTS) {
    const texts = fs.readdirSync(process.env.DRIFT_SB_LISTS).map((f) => fs.readFileSync(path.join(process.env.DRIFT_SB_LISTS, f), 'utf8'));
    const t0 = Date.now();
    const table = sb.compile(texts);
    console.log(`MESURE ${table.length} sites, ${(table.byteLength / 1e6).toFixed(1)} Mo, compilés en ${Date.now() - t0} ms`);
  }

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-sb-'));
  const filler = Array.from({ length: 200 }, (_, i) => `0.0.0.0 bidon${i}.exemple.xyz`).join('\n');
  sb.hooks.fetch = async () => `# liste d'essai\n0.0.0.0 piege.localhost\nhttps://cadre-piege.localhost/x\n${filler}\n`;
  sb.start({ dir, download: false });
  await sb.update();
  check('mise à jour : la table est écrite sur le disque et relue au lancement', sb.status().sites === 202 && fs.existsSync(path.join(dir, 'safe-browsing.bin')) && (sb.start({ dir, download: false }), sb.status().sites === 202));
  check('un sous-domaine d’un site listé l’est aussi ; un autre site non', sb.listedHost('www.piege.localhost') === 'piege.localhost' && sb.listedHost('sain.localhost') === '');

  const hits = [];
  const server = http.createServer((req, res) => { if (req.url !== '/favicon.ico') hits.push(req.headers.host); res.setHeader('content-type', 'text/html'); res.end(`<!doctype html><title>${req.headers.host}</title>ok`); });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const port = server.address().port;
  let sheet = null;
  sb.hooksWarn.opened = (s) => { sheet = s; };
  const safe = `http://sain.localhost:${port}/`;
  const tab = w.newTab(safe);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getURL() === safe, 'page saine');
  const wc = win.live.get(tab.id).wc;
  const bad = `http://www.piege.localhost:${port}/compte`;
  hits.length = 0;
  wc.loadURL(bad).catch(() => {});
  await until(() => sheet, 'avertissement');
  await sleep(200);
  const top = sheets.top(wc);
  check('site dangereux : rien n’est demandé au site, l’avertissement couvre l’onglet', !hits.length && !!top && top.kind === 'danger', JSON.stringify({ hits, kind: top && top.kind, url: wc.getURL() }));
  sheet.close('back');
  await sleep(300);
  check('« Revenir en lieu sûr » : l’onglet reste sur la page d’avant', wc.getURL() === safe && !hits.length);

  sheet = null;
  wc.loadURL(bad).catch(() => {});
  await until(() => sheet, 'avertissement (2)');
  sheet.close('proceed');
  await until(() => wc.getURL() === bad && !wc.isLoading(), 'ouverture quand même');
  check('« Ouvrir quand même » : le site s’ouvre, sans nouvel avertissement', hits.includes(`www.piege.localhost:${port}`));

  await globalAction('settings:set', { safeBrowsing: false });
  sheet = null;
  const t2 = w.newTab(`http://piege.localhost:${port}/`);
  await until(() => win.live.get(t2.id) && !win.live.get(t2.id).loading, 'réglage coupé');
  check('réglage coupé : aucun avertissement', !sheet && hits.includes(`piege.localhost:${port}`));
  await globalAction('settings:set', { safeBrowsing: true });

  w.close(t2.id, { silent: true, ask: false });
  w.close(tab.id, { silent: true, ask: false });
  server.close();
  sb.hooks.fetch = null;
  sb.hooksWarn.opened = null;
  sb.state.table = null;
  fs.rmSync(dir, { recursive: true, force: true });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
