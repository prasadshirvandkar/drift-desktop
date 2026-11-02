// Listes de filtres du bloqueur (src/main/filter-lists.js, moteur src/main/filters.js).
// Pas de réseau : les « téléchargements » rendent des listes fabriquées ici.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/filter-lists.js node scripts/dev.js --selftest
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { until, sleep } = require('./outils');

module.exports = async function filterListTests(ctx) {
  const { first: w, win, store } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const lists = require('../src/main/filter-lists');
  const adblock = require('../src/main/adblock');
  const before = adblock.getEngine();
  const wasOn = adblock.isEnabled();
  adblock.setEnabled(true);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-filters-'));

  const filler = Array.from({ length: 600 }, (_, i) => `||remplissage${i}.example^`).join('\n');
  const LIST = `[Adblock Plus 2.0]\n! Title: Essai\n/pubs/banniere.js\n||localhost^*/traceur.gif$image\n@@||localhost^*/pubs/autorise.js\n##.boite-pub\n127.0.0.1##.pub-du-site\n${filler}\n`;
  let serve = LIST;
  lists.hooks.fetch = async () => serve;

  lists.start({ dir, download: false });
  check('sans liste sur le disque : la liste de domaines seule', lists.status().ready === (before != null) && lists.status().updated === 0);
  adblock.setEngine(null);
  await lists.update();
  const st = lists.status();
  check('téléchargement : les quatre listes enregistrées, moteur prêt', st.ready && st.updated > 0 && st.lists.length === 4 && fs.readdirSync(dir).filter((f) => f.endsWith('.txt')).length === 4, JSON.stringify(st));

  const hits = [];
  const server = http.createServer((req, res) => {
    hits.push(req.url);
    if (req.url.endsWith('.js')) { res.setHeader('content-type', 'text/javascript'); return res.end('window.vu = (window.vu || 0) + 1;'); }
    if (req.url.endsWith('.gif')) { res.setHeader('content-type', 'image/gif'); return res.end(Buffer.from('R0lGODlhAQABAAAAACw=', 'base64')); }
    res.setHeader('content-type', 'text/html');
    const p = server.address().port;
    res.end(`<!doctype html><title>Filtres</title>
      <div class="boite-pub" id="a">pub</div><div class="pub-du-site" id="b">pub</div><div class="texte" id="c">texte</div>
      <script src="http://localhost:${p}/pubs/banniere.js"></script><script src="http://localhost:${p}/pubs/autorise.js"></script>
      <img src="http://localhost:${p}/x/traceur.gif"><script src="http://localhost:${p}/lib/ok.js"></script>`);
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://127.0.0.1:${server.address().port}/page`;
  const visit = async () => {
    hits.length = 0;
    const tab = w.newTab(url);
    await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && hits.includes('/lib/ok.js'), 'page filtrée');
    const wc = win.live.get(tab.id).wc;
    await sleep(150);
    const shown = await wc.executeJavaScript(`['a','b','c'].map((id) => getComputedStyle(document.getElementById(id)).display)`);
    w.close(tab.id, { silent: true, ask: false });
    return { hits: [...hits], shown };
  };
  const r = await visit();
  check('règles d’adresse : la bannière et le pixel bloqués, l’exception et le reste chargés',
    !r.hits.includes('/pubs/banniere.js') && !r.hits.includes('/x/traceur.gif') && r.hits.includes('/pubs/autorise.js') && r.hits.includes('/lib/ok.js'), JSON.stringify(r.hits));
  check('masquage : la boîte générique et celle du site cachées, le texte visible', r.shown[0] === 'none' && r.shown[1] === 'none' && r.shown[2] !== 'none', JSON.stringify(r.shown));

  // Rapport du panneau du site : ce qui a été bloqué sur la page, et le total.
  const privacy = require('../src/main/privacy');
  const essentials = require('../src/main/essentials');
  const rt = w.newTab(url);
  await until(() => win.live.get(rt.id) && !win.live.get(rt.id).loading && hits.filter((h) => h === '/lib/ok.js').length >= 2, 'page du rapport');
  const rwc = win.live.get(rt.id).wc;
  await until(() => privacy.report(rwc.id).page.length, 'blocages comptés');
  const rep = privacy.report(rwc.id);
  check('rapport : le domaine bloqué et son nombre ; le total compte depuis le premier lancement',
    rep.page.length === 1 && rep.page[0][0] === 'localhost' && rep.page[0][1] === 2 && rep.total >= 2 && rep.since <= Date.now(), JSON.stringify(rep));
  const panel = essentials.siteControl(w);
  await until(() => panel.view.webContents.executeJavaScript('!!document.querySelector("#c-report li")'), 'rapport affiché');
  const shownRep = await panel.view.webContents.executeJavaScript(`[...document.querySelectorAll('#c-report li')].map((li) => li.textContent).join('|') + '#' + document.querySelector('#c-report .total').textContent`);
  check('le panneau du site montre le rapport', shownRep.startsWith('localhost2#') && /\d/.test(shownRep.split('#')[1]), shownRep);
  panel.close(null);
  privacy.saveTotal();
  check('le total est gardé à la fermeture', store.state.blockedTotal.n >= rep.total);
  w.close(rt.id, { silent: true, ask: false });

  adblock.allowSite('127.0.0.1', true);
  const off = await visit();
  check('site en exception (bouclier) : rien de bloqué ni de masqué', off.hits.includes('/pubs/banniere.js') && off.shown.every((d) => d !== 'none'), JSON.stringify(off));
  adblock.allowSite('127.0.0.1', false);

  serve = '<html>portail captif</html>';
  await lists.update();
  check('téléchargement qui n’est pas une liste : l’ancienne version reste', lists.status().ready && fs.readFileSync(path.join(dir, 'easylist.txt'), 'utf8') === LIST && lists.status().error.includes('format'));

  server.close();
  lists.hooks.fetch = null;
  adblock.setEngine(before);
  adblock.setEnabled(wasOn);
  fs.rmSync(dir, { recursive: true, force: true });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
