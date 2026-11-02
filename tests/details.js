// Détails de la branche « médias » : image dans l'image par site, adresse du lien
// survolé, téléchargements, couleurs de la page…
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/details.js node scripts/dev.js --selftest
const outils = require('./outils');

const { sleep } = outils;
const until = (fn, label, timeout = 10000) => outils.until(fn, label, timeout);

module.exports = async function detailsTests(ctx) {
  const { first: w, store, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const d = w.data;
  await outils.profilPret(w);

  // === Image dans l'image automatique, site par site =====================================
  {
    const t = (k, v) => store.t(k, null, v);
    const s = store.state.settings;
    const saved = { pipTrigger: s.pipTrigger, pipOffSites: s.pipOffSites };
    s.pipTrigger = 'auto';
    s.pipOffSites = [];
    const tab = w.newTab('http://127.0.0.1:9/video');
    const rt = win.live.get(tab.id);
    await until(() => !rt.wc.isLoading(), 'onglet chargé');
    const url = 'https://Video.Exemple.test/regarder?v=1';
    const getURL = rt.wc.getURL;
    rt.wc.getURL = () => url;
    // Ce que Drift demande : l'ouverture d'une image dans l'image (src/main/pip.js), sans la faire.
    const pipMod = require('../src/main/pip');
    const open0 = pipMod.open;
    const asked = [];
    pipMod.open = (owner, r, opts = {}) => { asked.push(opts.auto ? 'auto' : 'demande'); return true; };
    const menu = () => w.pageMenuTemplate(rt, { x: 10, y: 10, mediaType: 'video', srcURL: '' });
    const box = () => menu().find((x) => x.label === t('ctx.pipAuto', { site: 'video.exemple.test' }));
    check('menu d’une vidéo : case « Automatique en quittant l’onglet, sur <site> », cochée par défaut', !!box() && box().type === 'checkbox' && box().checked === true);
    box().click();
    check('case décochée : le site est retenu, la case le montre', s.pipOffSites.join() === 'video.exemple.test' && box().checked === false && win.OrbeWindow.pipOff(url) && !win.OrbeWindow.pipOff('https://autre.test/'));
    w.autoPip(rt);
    check('site coupé : la vidéo n’y entre plus d’elle-même en image dans l’image', asked.length === 0);
    box().click();
    w.autoPip(rt);
    check('case recochée : le site est oublié, la vidéo suit de nouveau', s.pipOffSites.length === 0 && asked.join() === 'auto');
    s.pipTrigger = 'manual';
    w.autoPip(rt);
    check('réglage « seulement à la demande » : rien ne s’ouvre en quittant l’onglet, et la case par site n’est pas proposée', asked.join() === 'auto' && !box());
    s.pipTrigger = 'auto';
    pipMod.open = open0;
    const prefs = require('../src/main/prefs');
    check('liste des sites : seuls des noms d’hôte, sans doublon, 200 au plus', prefs.SETTABLE.pipOffSites(['a.test', 'b.test']) && !prefs.SETTABLE.pipOffSites(['a.test', 'a.test']) && !prefs.SETTABLE.pipOffSites(['<script>']) && !prefs.SETTABLE.pipOffSites('a.test') && !prefs.SETTABLE.pipOffSites(Array.from({ length: 201 }, (_, i) => `s${i}.test`))
      && win.OrbeWindow.togglePipSite('orbe://settings') === false && win.OrbeWindow.pipSite('file:///x') === '');
    rt.wc.getURL = getURL;
    rt.pip = false;
    w.close(tab.id, { silent: true, ask: false });
    Object.assign(s, saved);
  }

  // === Pastille de l'adresse du lien survolé ============================================
  {
    const tab = w.newTab('http://127.0.0.1:9/liens');
    const rt = win.live.get(tab.id);
    await until(() => !rt.wc.isLoading(), 'onglet chargé');
    const S = win.STATUS;
    const saved = { ...S, pointer: w.statusPointer };
    let pointer = { x: -500, y: -500 };
    w.statusPointer = () => pointer;
    S.expandAfter = 120;
    const motion0 = win.forceMotion(false);
    const page = win.boundsOf(rt.view);
    const long = 'https://exemple.invalid/' + 'chemin/'.repeat(40);
    const shortUrl = 'https://exemple.invalid/a';
    const box = () => win.boundsOf(w.statusView);
    w.linkStatus(rt, long);
    await until(() => w.status && w.statusView && w.statusView.getVisible(), 'pastille affichée');
    const b0 = box();
    check('adresse longue survolée : la pastille est d’abord courte, en bas à gauche de la page', b0.width === Math.min(S.short, page.width - 16) && b0.x === page.x + 6 && b0.y === page.y + page.height - 30 && b0.height === 26, JSON.stringify([b0, page]));
    await until(() => box().width > b0.width, 'pastille étendue', 3000);
    const full = Math.round(Math.min(page.width - 16, 14 + long.length * 6.6));
    check('pointeur resté sur le lien : elle s’étend à toute l’adresse (dans la limite de la page)', page.width - 16 <= S.short || box().width === full, JSON.stringify([box(), full]));
    // Le pointeur vient sur la pastille : elle passe de l'autre côté (et redevient courte si elle tenait toute la largeur).
    const b1 = box();
    pointer = { x: b1.x + 20, y: b1.y + 10 };
    await until(() => w.status.side === 'right', 'pastille écartée', 3000);
    const b2 = box();
    check('pointeur sur la pastille : elle s’écarte de l’autre côté de la page, hors du pointeur', b2.x + b2.width === page.x + page.width - 6 && (pointer.x < b2.x - S.margin || b2.width >= page.width / 2) && w.status.dodged === 1, JSON.stringify([b1, b2, pointer]));
    pointer = { x: -500, y: -500 };
    // Adresse courte : jamais étendue.
    w.linkStatus(rt, shortUrl);
    await until(() => w.status && w.status.url === shortUrl, 'adresse courte');
    const b3 = box();
    await sleep(S.expandAfter + 150);
    check('adresse courte : la pastille prend sa largeur et n’en change plus ; elle reste du côté où elle s’est écartée', box().width === b3.width && b3.width < S.short && w.status.side === 'right');
    w.linkStatus(rt, '');
    await until(() => !w.status && !w.statusView.getVisible() && !w.statusPoll, 'pastille retirée');
    check('lien quitté : la pastille disparaît et plus rien ne surveille le pointeur', true);
    Object.assign(S, { short: saved.short, expandAfter: saved.expandAfter });
    w.statusPointer = saved.pointer;
    win.forceMotion(motion0);
    w.close(tab.id, { silent: true, ask: false });
  }

  // === Téléchargement : un fichier tombe dans l'icône des téléchargements ================
  {
    const ui = (js) => w.ui.webContents.executeJavaScript(js);
    const sent = [];
    const realSend = w.ui.webContents.send.bind(w.ui.webContents);
    w.ui.webContents.send = (ch, p) => { if (ch === 'state') sent.push(p.downloadsStarted); return realSend(ch, p); };
    win.OrbeWindow.pushAll();
    await until(() => sent.length > 0, 'état envoyé à la barre');
    const n0 = sent[sent.length - 1];
    sent.length = 0;
    win.noteDownload('start', { id: 'essai-1', state: 'progressing' }, null);
    win.noteDownload('progress', { id: 'essai-1', state: 'progressing' }, null);
    win.noteDownload('start', { id: 'essai-2', state: 'progressing' }, null);
    win.OrbeWindow.pushAll();
    await until(() => sent.length > 0, 'état suivant envoyé');
    check('téléchargements commencés : comptés un par un (même sans page d’origine), et donnés à la barre latérale', typeof n0 === 'number' && sent[sent.length - 1] === n0 + 2, JSON.stringify(sent.slice(-3)));
    w.ui.webContents.send = realSend;
    win.noteDownload('done', { id: 'essai-1' }, null);
    win.noteDownload('done', { id: 'essai-2' }, null);
    check('compteur illisible : la barre n’anime rien et ne casse pas', (await ui('(() => { try { fxDownloads(undefined); fxDownloads("3"); fxDownloads(null); return true; } catch { return false; } })()')) === true);
  }

  // === Couleurs de la page : fond de la vue, barre d'outils teintée =======================
  {
    const http = require('http');
    const pageColor = require('../src/main/page-color');
    const ui = (js) => w.ui.webContents.executeJavaScript(js);
    check('couleur de fond annoncée par la page : lue comme des nombres seulement (rgb, rgba posé sur blanc), sinon blanc',
      pageColor.pick(['rgb(18, 18, 20)', 'rgb(255, 0, 0)']) === '#121214' && pageColor.pick(['rgba(0, 0, 0, 0)', 'rgb(10, 20, 30)']) === '#0a141e' && pageColor.pick(['rgba(0, 0, 0, 0.5)']) === '#808080'
      && ['url(javascript:1)', 'rgb(999, 0, 0)', 'red', 'rgb(1,2,3);background:url(x)', { a: 1 }, 'rgba(1, 2, 3, 7)', 'x'.repeat(100)].every((v) => pageColor.pick([v]) === '#ffffff') && pageColor.pick(null) === '#ffffff');
    check('couleur de thème : « #rrggbb » seulement (l’alpha est écarté), tout le reste est refusé', pageColor.theme('#1DB954') === '#1db954' && pageColor.theme('#1db954ff') === '#1db954' && [null, 'red', '#fff', 'url(x)', '#1db95', 12].every((v) => pageColor.theme(v) === null));
    const server = http.createServer((req, res) => {
      res.setHeader('content-type', 'text/html; charset=utf-8');
      res.end(req.url === '/sombre'
        ? '<!doctype html><meta charset="utf-8"><meta name="theme-color" content="#1db954"><title>Sombre</title><body style="background:#121214;color:#eee">sombre</body>'
        : '<!doctype html><meta charset="utf-8"><title>Claire</title><body>claire</body>');
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    const base = `http://127.0.0.1:${server.address().port}`;
    const toolbar0 = store.state.settings.showToolbar;
    store.state.settings.showToolbar = true;
    const tab = w.newTab(base + '/sombre');
    const rt = () => win.live.get(tab.id);
    await until(() => rt() && rt().bg === '#121214', 'fond de la page relevé');
    check('page sombre : la vue de l’onglet prend la couleur de fond de la page (redimensionner ne découvre plus de blanc)', rt().bg === '#121214');
    await until(() => rt().themeColor === '#1db954', 'couleur de thème reçue');
    w.layout();
    win.OrbeWindow.pushAll();
    await until(() => ui('document.getElementById("toolbar").classList.contains("tinted")'), 'barre d’outils teintée');
    const look = () => ui('(() => { const b = document.getElementById("toolbar"); return { page: b.style.getPropertyValue("--page"), sombre: b.classList.contains("on-dark"), fond: getComputedStyle(b, "::before").backgroundColor }; })()');
    // (La teinte arrive en fondu : on lit la couleur une fois posée.)
    await until(async () => (await look()).fond === 'rgb(29, 185, 84)', 'teinte posée').catch(() => {});
    const tinted = await look();
    const darkTint = await ui('(() => { fxToolbar("#101014"); const d = document.getElementById("toolbar").classList.contains("on-dark"); fxToolbar("#1db954"); return d; })()');
    check('barre d’outils : teintée par la couleur de thème de la page ; texte sombre sur couleur claire, clair sur couleur sombre', tinted.page === '#1db954' && tinted.fond === 'rgb(29, 185, 84)' && tinted.sombre === false && darkTint === true, JSON.stringify(tinted));
    w.navigate(base + '/claire', tab.id);
    await until(() => w.data.tabs[tab.id].title === 'Claire' && rt().bg === '#ffffff', 'page claire');
    win.OrbeWindow.pushAll();
    await until(() => ui('!document.getElementById("toolbar").classList.contains("tinted")'), 'teinte retirée');
    check('page sans couleur de thème : la barre reprend ses couleurs, la vue redevient blanche', rt().themeColor === null && rt().bg === '#ffffff' && (await ui('document.getElementById("toolbar").style.getPropertyValue("--page")')) === '');
    check('couleur illisible donnée à la barre : ignorée', (await ui('(() => { fxToolbar("red;background:url(x)"); fxToolbar({}); return document.getElementById("toolbar").classList.contains("tinted"); })()')) === false);
    w.close(tab.id, { silent: true, ask: false });
    store.state.settings.showToolbar = toolbar0;
    w.layout();
    win.OrbeWindow.pushAll();
    server.close();
    if (server.closeAllConnections) server.closeAllConnections();
  }

  await sleep(30);
  return failed;
};
