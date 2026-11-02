// Page des téléchargements (src/renderer/downloads.html, `dl:list` et `dl:clear` de src/main/downloads.js).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/downloads-page.js node scripts/dev.js --selftest
const fs = require('fs');
const os = require('os');
const path = require('path');
const outils = require('./outils');

const until = (fn, label, timeout = 10000) => outils.until(fn, label, timeout);

module.exports = async function downloadsPageTests(ctx) {
  const { first: w, store, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const downloads = require('../src/main/downloads');
  const saved = store.state.downloads;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-dl-'));
  const file = path.join(dir, 'rapport.pdf');
  fs.writeFileSync(file, 'x'.repeat(2048));
  const now = Date.now();
  store.state.downloads = [
    { id: 'p1', name: 'rapport.pdf', path: file, url: 'https://fichiers.exemple.fr/rapport.pdf', state: 'completed', total: 2048, received: 2048, at: now - 1000, marked: true },
    { id: 'p2', name: 'parti.zip', path: path.join(dir, 'parti.zip'), url: 'https://fichiers.exemple.fr/parti.zip', state: 'completed', total: 10, received: 10, at: now - 2000 },
    { id: 'p3', name: 'coupé <b>gras</b>.iso', path: path.join(dir, 'x.iso'), url: 'https://fichiers.exemple.fr/x.iso', state: 'interrupted', total: 100, received: 40, at: now - 864e5 - 5000, canResume: false },
  ];

  const list = await downloads.action('dl:list');
  check('dl:list : chaque téléchargement, son état et si son fichier est encore là', list.length === 3 && list[0].exists === true && list[1].exists === false && list[2].state === 'interrupted' && typeof list[0].name === 'string');

  w.run('downloads');
  const tab = Object.values(w.data.tabs).find((x) => x.url.startsWith('orbe://app/downloads.html'));
  const rt = tab && win.live.get(tab.id);
  await until(() => rt && !rt.wc.isLoading() && rt.wc.executeJavaScript('document.querySelectorAll("#list .line").length === 3'), 'lignes des téléchargements');
  const shown = await rt.wc.executeJavaScript(`({
    days: document.querySelectorAll('#list h2').length,
    done: document.querySelectorAll('#list .line.done').length,
    gone: document.querySelectorAll('#list .line.gone').length,
    bold: document.querySelectorAll('#list b').length,
    retry: [...document.querySelectorAll('#list .ib')].some((b) => b.title === ${JSON.stringify(store.t('dl.retry'))}),
  })`);
  check('⇧⌘J ouvre la page des téléchargements : par jour, fichier présent ou supprimé, « Réessayer » pour l’interrompu, noms posés comme du texte',
    tab.internal === true && shown.days === 2 && shown.done === 1 && shown.gone === 1 && shown.bold === 0 && shown.retry, JSON.stringify(shown));
  await rt.wc.executeJavaScript(`document.getElementById('q').value = 'rapport'; document.getElementById('q').dispatchEvent(new Event('input')); 1`);
  check('recherche dans la page', await rt.wc.executeJavaScript('document.querySelectorAll("#list .line").length') === 1);

  await downloads.action('dl:clear');
  check('« Effacer la liste » : la liste se vide, les fichiers restent sur le disque', store.state.downloads.length === 0 && fs.existsSync(file));
  w.close(tab.id, { silent: true, ask: false });

  store.state.downloads = saved;
  fs.rmSync(dir, { recursive: true, force: true });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
