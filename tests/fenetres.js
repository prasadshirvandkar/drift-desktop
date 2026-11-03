// Vue scindée, menus de page et raccourcis divers.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/fenetres.js node scripts/dev.js --selftest
const http = require('http');
const { clipboard, Menu, screen } = require('electron');

const { sleep, until, milieu, ignorer, profilPret } = require('./outils');

function serve() {
  const page = (title, body) => `<!doctype html><meta charset="utf-8"><title>${title}</title><body style="font:16px sans-serif;margin:0;padding:40px">${body}</body>`;
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    res.setHeader('content-type', 'text/html; charset=utf-8');
    res.setHeader('cache-control', 'no-store');
    const m = /^\/p\/(\w+)$/.exec(url.pathname);
    if (m) return res.end(page('Page ' + m[1], `<h1>${m[1]}</h1><p class="texte">orbe</p>`));
    if (url.pathname === '/liens') return res.end(page('Liens', `<a id="lien" href="/p/cible" style="position:fixed;left:0;top:0;width:300px;height:120px;background:#def;display:block">vers la cible</a><input id="champ" style="position:fixed;left:0;top:200px">`));
    if (url.pathname === '/boost') return res.end(page('Boost', '<h1 id="t">Titre</h1><p class="pub">publicité</p><p id="reste">reste</p><iframe id="cadre" src="/p/cadre" style="width:200px;height:80px"></iframe>'));
    if (url.pathname === '/video') return res.end(page('Vidéo', `<video id="v" style="position:fixed;left:0;top:0;width:320px;height:180px;background:#000" playsinline muted></video><script>
      window.start = async () => {
        const c = document.createElement('canvas'); c.width = 320; c.height = 180;
        const g = c.getContext('2d'); let n = 0;
        setInterval(() => { g.fillStyle = 'hsl(' + (n++ % 360) + ' 70% 50%)'; g.fillRect(0, 0, 320, 180); }, 40);
        const v = document.getElementById('v'); v.srcObject = c.captureStream(25); await v.play(); return true;
      };
    </script>`));
    res.statusCode = 404;
    return res.end(page('404', 'introuvable'));
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

module.exports = async function fenetresTests(ctx) {
  const { first: w, store, win, commands, openUrl, OrbeWindow } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const ui = (js) => w.ui.webContents.executeJavaScript(js);
  const d = w.data;
  const t = (k, v) => store.t(k, null, v);
  const labels = (tpl) => tpl.filter((x) => x.type !== 'separator' && x.visible !== false).map((x) => x.label);
  const item = (tpl, key, vars) => tpl.find((x) => x.label === t(key, vars));

  await until(() => ui('typeof S === "object" && S !== null'), 'coque chargée', 20000);
  const env = await milieu(w);
  await profilPret(w);
  const server = await serve();
  const port = server.address().port;
  const base = `http://127.0.0.1:${port}`;
  const home = w.spaceId;
  const space = store.makeSpace('Fenêtres', '🪟', '#22c55e');
  d.spaces.push(space);
  w.switchSpace(space.id);
  const open = async (path, title) => {
    const tab = w.newTab(base + path);
    await until(() => d.tabs[tab.id] && d.tabs[tab.id].title === title && !win.live.get(tab.id).loading, 'page ' + path, 15000);
    return tab.id;
  };
  const bounds = (id) => win.live.get(id).view.getBounds();
  const panes = () => w.paneRects(w.contentRect(), w.visibleIds());
  console.log('\nVue scindée, petite fenêtre, aperçu, Boosts\n');

  // === Vue scindée ===========================================================
  const A = await open('/p/a', 'Page a');
  const B = await open('/p/b', 'Page b');
  const C = await open('/p/c', 'Page c');
  w.splitWith(A, B);
  w.splitWith(B, C);
  await sleep(150);
  {
    const ps = panes();
    check('vue scindée à trois volets : chaque page sous la petite barre de son volet',
      w.visibleIds().join() === [A, B, C].join() && ps.every((p, i) => p.bar === win.SPLIT_BAR && bounds(w.visibleIds()[i]).y === p.y + p.bar && bounds(w.visibleIds()[i]).height === p.height - p.bar && bounds(w.visibleIds()[i]).x === p.x),
      JSON.stringify([ps, [A, B, C].map(bounds)]));
    await until(() => ui('document.querySelectorAll("#pane-bars .pane-bar").length === 3'), 'trois petites barres');
    const bars = await ui(`[...document.querySelectorAll('#pane-bars .pane-bar')].map((b) => ({ id: b.dataset.pane, actif: b.classList.contains('active'), texte: b.querySelector('.pane-text').textContent, x: b.offsetLeft, y: b.offsetTop, w: b.offsetWidth }))`);
    // Short address by default, as in Arc (`showFullUrl`): the site's name; with the full address, the path too.
    const full = store.state.settings.showFullUrl !== false;
    check('petite barre de chaque volet : son adresse, à sa place', bars.map((b) => b.id).join() === [A, B, C].join() && bars.every((b, i) => b.x === ps[i].x && b.y === ps[i].y && b.w === ps[i].width && (full ? b.texte.includes('/p/' + 'abc'[i]) : b.texte === new URL(base).host)), JSON.stringify(bars));
    await until(() => ui(`document.querySelector('#pane-bars .pane-bar.active') && document.querySelector('#pane-bars .pane-bar.active').dataset.pane === ${JSON.stringify(w.activeId)}`), 'barre du volet actif');
    const ring = await ui(`(() => { const r = document.getElementById('pane-ring'); return { on: r.classList.contains('on'), x: r.offsetLeft, y: r.offsetTop, w: r.offsetWidth, h: r.offsetHeight }; })()`);
    const act = ps[w.visibleIds().indexOf(w.activeId)];
    check('le volet actif se distingue : barre marquée et liseré autour de lui', ring.on && ring.x === act.x && ring.y === act.y && ring.w === act.width && ring.h === act.height, JSON.stringify([ring, act]));
  }

  w.activate(A);
  w.run('nextPane');
  const n1 = w.activeId;
  w.run('nextPane');
  const n2 = w.activeId;
  w.run('nextPane');
  const n3 = w.activeId;
  w.run('prevPane');
  check('⌃⇧] / ⌃⇧[ : volet suivant et précédent, en boucle', n1 === B && n2 === C && n3 === A && w.activeId === C, [n1, n2, n3, w.activeId].join());
  await until(() => ui(`document.querySelector('#pane-bars .pane-bar.active').dataset.pane === ${JSON.stringify(C)}`), 'liseré sur le volet atteint');
  check('⌃⇧] et ⌃⇧[ figurent parmi les raccourcis modifiables', ['nextPane', 'prevPane', 'expandSplit', 'separateAll'].every((n) => require('../src/main/shortcuts').list().some((g) => g.items.some((x) => x.name === n))));

  // Déplacer un volet, parts conservées
  w.activate(A);
  w.resizeSplit(0, panes()[0].x + panes()[0].width + 4 + 90);
  const wide = panes()[0].width;
  check('déplacer un volet : il change de place avec son voisin et garde sa largeur', w.movePane(A, 1) && w.visibleIds().join() === [B, A, C].join() && Math.abs(panes()[1].width - wide) <= 1 && bounds(A).x > bounds(B).x, JSON.stringify(panes()));
  check('déplacer un volet : rien au bout de la rangée', w.movePane(C, 1) === false && w.movePane(B, -1) === false);
  w.movePane(A, -1);

  // Parts conservées au redémarrage (SCI-8)
  {
    const ratios = [...w.groupOf(A).ratios];
    const reread = store.normalize(JSON.parse(JSON.stringify(store.packSplits(store.state))));
    const sp = reread.spaces.find((x) => x.id === space.id);
    check('tailles des volets conservées au redémarrage', sp.splits.length === 1 && Array.isArray(sp.splits[0].ratios) && sp.splits[0].ratios.every((r, i) => Math.abs(r - ratios[i]) < 1e-9), JSON.stringify([ratios, sp.splits[0].ratios, sp.splitRatios]));
    const broken = JSON.parse(JSON.stringify(store.state));
    broken.spaces.find((x) => x.id === space.id).splitRatios = { [A]: [5, 'x', -1] };
    check('parts illisibles dans le fichier : ignorées (parts égales)', !store.normalize(broken).spaces.find((x) => x.id === space.id).splits[0].ratios);
  }

  // Agrandir le volet actif (« Expand Current Split »)
  w.activate(B);
  w.run('expandSplit');
  const big = panes().map((p) => p.width);
  w.run('expandSplit');
  const even = panes().map((p) => p.width);
  check('« Agrandir ce volet » : le volet actif prend la place, une seconde fois les parts redeviennent égales', big[1] > big[0] * 3 && big[1] > big[2] * 3 && Math.abs(even[0] - even[1]) <= 1 && Math.abs(even[1] - even[2]) <= 1, JSON.stringify([big, even]));

  // Sens conservé quand le premier volet s'en va
  w.run('splitDirection');
  check('vue empilée : la barre de chaque volet reste au-dessus de sa page', w.isVertical(w.groupOf(A)) && panes().every((p, i) => bounds(w.visibleIds()[i]).y === p.y + p.bar) && bounds(B).y > bounds(A).y);
  w.closeSplitPane(A);
  check('fermer le premier volet d’une vue empilée : les autres restent empilés', w.visibleIds().join() === [B, C].join() && w.isVertical(w.groupOf(B)) && bounds(C).y > bounds(B).y && !!d.tabs[A]);
  w.run('splitDirection');
  w.splitWith(B, A, true, true);
  w.layout();
  check('nouveau volet placé avant un autre', w.visibleIds().join() === [A, B, C].join());

  // Menu de la petite barre
  {
    const tpl = w.paneMenuTemplate(B);
    check('menu d’un volet : copier l’adresse, actualiser, déplacer, agrandir, empiler, séparer, fermer',
      labels(tpl).join('|') === ['edit.copyUrl', 'ctx.reload', 'tabs.duplicate', 'tabs.mute', 'pane.moveLeft', 'pane.moveRight', 'view.expandSplit', 'pane.stacked', 'view.separateSplit', 'tabs.separateAll', 'view.closeSplit'].map((k) => t(k)).join('|'), labels(tpl).join('|'));
    item(tpl, 'pane.moveRight').click();
    check('menu d’un volet : « Déplacer vers la droite »', w.visibleIds().join() === [A, C, B].join());
    item(w.paneMenuTemplate(B), 'pane.moveLeft').click();
    item(w.paneMenuTemplate(B), 'pane.stacked').click();
    const stacked = w.isVertical(w.groupOf(B));
    check('menu d’un volet, vue empilée : « vers le haut », « vers le bas », « côte à côte »', stacked && [t('pane.moveUp'), t('pane.moveDown'), t('pane.sideBySide')].every((l) => labels(w.paneMenuTemplate(B)).includes(l)));
    item(w.paneMenuTemplate(B), 'pane.sideBySide').click();
    check('une page seule n’a pas de menu de volet', w.paneMenuTemplate('inconnu').length === 0);
  }

  // Petite barre : adresse (⌘L du volet), fermeture
  w.activate(A);
  await w.handle('paneEdit', C);
  check('clic sur l’adresse d’un volet : il devient actif et son adresse se modifie', w.activeId === C && w.modalMode === 'command' && w.commandMode === 'edit');
  w.runItem({ url: base + '/p/d' });
  await until(() => d.tabs[C].title === 'Page d', 'le volet a suivi la nouvelle adresse');
  check('⌘L en vue scindée : seule l’adresse du volet actif change', d.tabs[A].url === base + '/p/a' && d.tabs[B].url === base + '/p/b' && d.tabs[C].url === base + '/p/d' && w.visibleIds().length === 3);
  await w.handle('paneClose', B);
  check('« × » d’un volet : il quitte la vue scindée, son onglet reste ouvert', w.visibleIds().join() === [A, C].join() && !!d.tabs[B] && space.today.includes(B) && w.activeId === C);
  check('messages de la barre d’un volet : identifiant inconnu ou non affiché ignoré', w.handle('paneClose', 'nimporte') === undefined && w.handle('paneMenu', B) === undefined && w.handle('paneEdit', B) === undefined && w.visibleIds().length === 2);

  // Dépôt d'un onglet sur un côté d'un volet
  {
    const ps = panes();
    const left = { x: ps[0].x + 20, y: ps[0].y + ps[0].height / 2 };
    const tgt = w.dropTargetAt(left.x, left.y);
    check('glisser un onglet : la moitié gauche d’un volet vise la place avant lui, la droite la place après', tgt.id === A && tgt.before === true && tgt.zone.x === 0 && tgt.zone.w === Math.round(ps[0].width / 2) && w.dropTargetAt(ps[1].x + ps[1].width - 10, left.y).before === false && w.dropTargetAt(ps[1].x + ps[1].width - 10, left.y).id === C, JSON.stringify(tgt));
    w.dragZone(true);
    await until(() => w.dropView && !w.dropView.webContents.isLoading() && w.dropView.webContents.executeJavaScript('!document.getElementById("drop").hidden'), 'zone de dépôt');
    w.handle('dragZoneOver', left);
    await until(() => w.dropView.webContents.executeJavaScript(`(() => { const l = document.getElementById('drop-label'); return document.getElementById('drop').classList.contains('over') && l.style.left === '6px' && l.style.width === '${Math.round(ps[0].width / 2) - 12}px'; })()`), 'côté gauche éclairé');
    check('glisser un onglet : la zone de dépôt éclaire le côté visé', true);
    w.handle('dropSplit', { id: B, x: left.x, y: left.y });
    check('lâcher un onglet sur le bord gauche d’un volet : il se place avant lui', w.visibleIds().join() === [B, A, C].join() && w.activeId === B, w.visibleIds().join());
    const now = panes();
    w.handle('dropSplit', { id: B, x: now[2].x + now[2].width - 10, y: left.y });
    check('lâcher un volet de la vue scindée sur un autre bord : il change seulement de place', w.visibleIds().join() === [A, C, B].join() && w.splits.filter((g) => g.includes(B)).length === 1);
    const E = w.createTab('http://127.0.0.1:9/e', { space }).id;
    const F = w.createTab('http://127.0.0.1:9/f', { space }).id;
    w.handle('dropSplit', { id: E, x: now[0].x + 10, y: left.y });
    const toasts = [];
    const toast = w.toast;
    w.toast = (text) => toasts.push(text);
    w.handle('dropSplit', { id: F, x: now[0].x + 10, y: left.y });
    w.toast = toast;
    check('cinquième volet refusé, avec un message', w.visibleIds().length === 4 && !w.groupOf(F) && toasts.join() === t('toast.splitMax'), JSON.stringify([w.visibleIds().length, toasts]));
    w.closeSplitPane(E);
    for (const id of [E, F]) w.close(id, { silent: true, ask: false });
    w.layout();
  }

  // ⌥clic sur un onglet de la barre latérale ; ⌥⌘clic : petite fenêtre
  {
    w.separateAll(A);
    check('« Séparer tous les onglets » : chaque page redevient un onglet', w.splits.every((g) => !g.includes(A)) && w.visibleIds().length === 1 && [A, B, C].every((id) => space.today.includes(id)));
    w.activate(A);
    await until(() => ui(`!!document.querySelector('#today .row.tab[data-id="${B}"]') && !document.querySelector('#pane-bars .pane-bar')`), 'lignes de la barre');
    await ui(`document.querySelector('#today .row.tab[data-id="${B}"]').dispatchEvent(new MouseEvent('click', { bubbles: true, altKey: true }))`);
    await until(() => w.visibleIds().join() === [A, B].join(), '⌥clic : vue scindée');
    check('⌥clic sur un onglet de la barre latérale : vue scindée avec la page affichée', w.groupOf(A).join() === [A, B].join() && w.activeId === B);
    w.run('separateSplit');
    check('« Séparer la page de la vue scindée » : la page affichée reste seule', w.visibleIds().join() === [B].join() && !w.groupOf(A));
  }

  // Message au-dessus du volet concerné
  {
    w.splitWith(A, B);
    w.activate(B);
    w.toast('essai');
    await until(() => w.toastView && w.win.contentView.children.includes(w.toastView) && w.toastView.getBounds().width > 0, 'message affiché');
    const tb = w.toastView.getBounds();
    const pb = bounds(B);
    check('message affiché au-dessus du volet actif, pas à cheval sur les deux', tb.x >= pb.x && tb.x + tb.width <= pb.x + pb.width && tb.y >= pb.y && tb.y < pb.y + 40, JSON.stringify([tb, pb]));
    w.activate(A);
    w.toast('essai');
    await sleep(60);
    const ta = w.toastView.getBounds();
    check('le message suit le volet actif', ta.x >= bounds(A).x && ta.x + ta.width <= bounds(A).x + bounds(A).width, JSON.stringify([ta, bounds(A)]));
    w.separateAll(A);
  }

  // Tab dropped on another sidebar tab (BL-98)
  {
    w.handle('splitOnTab', { id: C, target: A, before: true });
    check('tab dropped on the left half of another sidebar tab: a split, the dropped tab on the left, next to the target in its list',
      w.groupOf(A).join() === [C, A].join() && w.visibleIds().join() === [C, A].join() && w.activeId === C && space.today.indexOf(C) === space.today.indexOf(A) - 1, JSON.stringify(space.today));
    w.separateAll(A);
    w.togglePin(B);
    w.handle('splitOnTab', { id: C, target: B, before: false });
    const at = w.placeOf(B);
    check('… dropped on the right half of a pinned tab: the split stays in Pinned, where the target sits',
      w.groupOf(B).join() === [B, C].join() && w.placeOf(C).list === 'pinned' && w.placeOf(C).index === at.index + 1 && w.activeId === C, JSON.stringify(w.placeOf(C)));
    const groups = JSON.stringify(w.splits);
    check('splitOnTab ignores a tab dropped on itself or an unknown tab',
      w.handle('splitOnTab', { id: A, target: A }) === undefined && w.handle('splitOnTab', { id: A, target: 'nowhere' }) === undefined && w.handle('splitOnTab', null) === undefined && JSON.stringify(w.splits) === groups);
    w.separateAll(B);
    for (const id of [B, C]) w.move({ id, to: 'today', index: 0 });
    w.activate(A);
  }

  // ⌥clic sur un lien de la page : vue scindée
  {
    const L = await open('/liens', 'Liens');
    const rt = win.live.get(L);
    const wc = rt.wc;
    const key = (type, on) => wc.sendInputEvent({ type, keyCode: 'Alt', modifiers: on ? ['alt'] : [] });
    const mouse = (type, extra = {}) => wc.sendInputEvent({ type, x: 60, y: 50, button: 'left', clickCount: 1, ...extra });
    wc.focus();
    mouse('mouseMove', { button: undefined });
    await sleep(60);
    mouse('mouseMove', { x: 70, y: 60, button: undefined });
    let hovered = true;
    try { await until(() => rt.hoverUrl === base + '/p/cible', 'lien survolé', 4000); } catch { hovered = false; }
    if (!hovered) {
      // Écran inactif : le moteur ne signale pas le lien survolé. Le reste du chemin est essayé tel quel.
      if (env.vivant) check('⌥clic sur un lien : le moteur signale le lien survolé', false, String(rt.hoverUrl));
      else ignorer('⌥clic sur un lien : survol signalé par le moteur', env.raison);
      rt.hoverUrl = base + '/p/cible';
    }
    key('keyDown', true);
    await until(() => rt.alt === true, '⌥ vue par Orbe');
    const count = space.today.length;
    mouse('mouseDown');
    mouse('mouseUp');
    await until(() => space.today.length === count + 1 && w.visibleIds().length === 2, 'lien ouvert en vue scindée');
    key('keyUp', false);
    const N = w.visibleIds()[1];
    await until(() => d.tabs[N].title === 'Page cible', 'page du lien chargée');
    check('⌥clic sur un lien : il s’ouvre dans un nouveau volet, à droite de la page', w.visibleIds()[0] === L && d.tabs[N].url === base + '/p/cible' && w.activeId === N && d.tabs[L].url === base + '/liens');
    check('⌥clic sur un lien : rien n’est téléchargé, la page d’origine ne reçoit pas le clic', !store.state.downloads.some((x) => String(x.url || '').includes('/p/cible')) && await wc.executeJavaScript('location.pathname') === '/liens');
    // Sans ⌥ : le clic suit le lien normalement.
    w.closeSplitPane(N);
    w.close(N, { silent: true, ask: false });
    w.activate(L);
    await sleep(80);
    wc.focus();
    mouse('mouseMove', { button: undefined });
    mouse('mouseDown');
    mouse('mouseUp');
    await until(() => d.tabs[L].title === 'Page cible', 'clic ordinaire : lien suivi');
    check('sans ⌥, le clic suit le lien dans la page', w.visibleIds().length === 1 && d.tabs[L].url === base + '/p/cible');
    check('adresse survolée venue d’ailleurs que du Web : ⌥clic sans effet', w.splitLink(L, 'file:///etc/passwd') === undefined && w.splitLink(L, 'orbe://app/settings.html') === undefined && w.splitLink('inconnu', base + '/p/a') === undefined && w.visibleIds().length === 1);
    w.close(L, { silent: true, ask: false });
  }


  // === Divers : copie d'adresse, menus de page et de la barre d'outils, raccourcis ===
  {
    const { cleanUrl } = win;
    const cases = [
      ['https://exemple.org/a?utm_source=x&utm_medium=y&id=3&fbclid=abc#ancre', 'https://exemple.org/a?id=3#ancre'],
      ['https://exemple.org/a?gclid=1&msclkid=2&mc_eid=3', 'https://exemple.org/a'],
      ['https://www.instagram.com/p/Cabc/?igshid=xyz&igsh=abc', 'https://www.instagram.com/p/Cabc/'],
      ['https://www.amazon.fr/Un-Produit-Long/dp/B0ABCDEFGH/ref=sr_1_1?crid=1&keywords=x&qid=2', 'https://www.amazon.fr/dp/B0ABCDEFGH'],
      ['https://www.amazon.com/gp/product/B0ABCDEFGH?psc=1', 'https://www.amazon.com/dp/B0ABCDEFGH'],
      ['https://youtu.be/abc?si=jeton&t=10', 'https://youtu.be/abc?t=10'],
      ['https://exemple.org/recherche?si=utile&q=orbe', 'https://exemple.org/recherche?si=utile&q=orbe'],
      ['https://exemple.org/a?b=1', 'https://exemple.org/a?b=1'],
      ['orbe://app/library.html?utm_source=x', 'orbe://app/library.html?utm_source=x'],
      ['pas une adresse', 'pas une adresse'],
    ];
    check('copie d’adresse : paramètres de pistage retirés (utm_*, fbclid, igshid…), fiche Amazon réduite au produit, le reste intact', cases.every(([a, b]) => cleanUrl(a) === b), JSON.stringify(cases.filter(([a, b]) => cleanUrl(a) !== b).map(([a]) => [a, cleanUrl(a)])));
    const P = w.newTab(base + '/p/suivi?utm_source=lettre&id=7&fbclid=zzz');
    await until(() => d.tabs[P.id].title === 'Page suivi' && !win.live.get(P.id).loading, 'page à l’adresse pistée');
    const clip = await clipboard.readText();
    const toasts = [];
    const toast = w.toast;
    w.toast = (text) => toasts.push(text);
    w.run('copyUrl');
    await until(async () => (await clipboard.readText()) === base + '/p/suivi?id=7', 'adresse copiée sans pistage');
    w.run('copyUrlMarkdown');
    await until(async () => (await clipboard.readText()) === `[Page suivi](${base}/p/suivi?id=7)`, 'Markdown sans pistage');
    // (Le pistage est déjà retiré au chargement, src/main/privacy.js ; la copie le retirerait aussi.)
    check('⇧⌘C et ⌥⇧⌘C copient l’adresse sans ses paramètres de pistage', !d.tabs[P.id].url.includes('utm_source') && toasts.length === 2);

    // Zoom : pourcentage affiché
    toasts.length = 0;
    const pwc = win.live.get(P.id).wc;
    w.run('zoomIn');
    const z1 = pwc.getZoomLevel();
    w.run('zoomOut');
    w.run('zoomOut');
    const z2 = pwc.getZoomLevel();
    w.run('actualSize');
    check('⌘+ / ⌘- / ⌘0 : zoom de la page, pourcentage affiché à chaque fois', z1 === 0.5 && z2 === -0.5 && pwc.getZoomLevel() === 0 && toasts.join('|') === 'Zoom 110 %|Zoom 100 %|Zoom 91 %|Zoom 100 %', JSON.stringify([z1, z2, toasts]));
    w.toast = toast;
    await clipboard.writeText(clip);

    // Messages : au-dessus de la page, cliquables
    let clicked = 0;
    w.toast('Message d’essai', null, () => { clicked += 1; });
    await until(() => w.toastView && !w.toastView.webContents.isLoading() && w.win.contentView.children.includes(w.toastView) && w.toastView.webContents.executeJavaScript(`!document.getElementById('toast').hidden && document.getElementById('toast').textContent === 'Message d’essai'`), 'message affiché');
    const kids = w.win.contentView.children;
    check('message (toast) : affiché par-dessus la page', kids.indexOf(w.toastView) > kids.indexOf(win.live.get(P.id).view) && w.toastView.getBounds().y >= win.live.get(P.id).view.getBounds().y);
    await w.toastView.webContents.executeJavaScript(`document.getElementById('toast').click()`);
    await until(() => clicked === 1 && !w.win.contentView.children.includes(w.toastView), 'clic sur le message');
    check('message cliquable : le clic lance son action et le fait disparaître', clicked === 1 && w.toastAction === null);
    w.toast('Sans action');
    await until(() => w.win.contentView.children.includes(w.toastView), 'second message');
    await w.handle('toastClick');
    check('message sans action : le clic le fait seulement disparaître', !w.win.contentView.children.includes(w.toastView) && clicked === 1);

    // Menus de page
    const rt = win.live.get(P.id);
    const menu = (p) => w.pageMenuTemplate(rt, { x: 10, y: 10, mediaType: 'none', ...p });
    const link = menu({ linkURL: base + '/p/cible' });
    check('menu de page, lien : nouvel onglet, vue scindée, copier, inspecter', labels(link).join('|') === ['ctx.openNewTab', 'ctx.openSplit', 'ctx.copyLink', 'ctx.inspect'].map((k) => t(k)).join('|'), labels(link).join('|'));
    const n0 = space.today.length;
    item(link, 'ctx.openNewTab').click();
    check('menu de page, lien : « nouvel onglet » l’ouvre en arrière-plan, juste après', space.today.length === n0 + 1 && w.activeId === P.id && space.today[space.today.indexOf(P.id) + 1] && d.tabs[space.today[space.today.indexOf(P.id) + 1]].url === base + '/p/cible');
    const bg = space.today[space.today.indexOf(P.id) + 1];
    item(link, 'ctx.openSplit').click();
    const sv = w.visibleIds();
    check('menu de page, lien : « vue scindée » l’ouvre dans un volet à côté', sv.length === 2 && sv[0] === P.id && d.tabs[sv[1]].url === base + '/p/cible');
    w.closeSplitPane(sv[1]);
    w.activate(P.id);
    for (const id of [bg, sv[1]]) w.close(id, { silent: true, ask: false });
    w.activate(P.id);
    const selMenu = menu({ selectionText: 'orbe' });
    check('menu de page, sélection : copier, rechercher, copier en citation', labels(selMenu).join('|') === [t('edit.copy'), t('ctx.searchFor', { text: 'orbe' }), t('edit.copyUrlQuote'), t('ctx.inspect')].join('|'), labels(selMenu).join('|'));
    await pwc.executeJavaScript('getSelection().selectAllChildren(document.querySelector(".texte")); true');
    item(selMenu, 'edit.copyUrlQuote').click();
    await until(async () => (await clipboard.readText()) === `> orbe\n>\n> — [Page suivi](${base}/p/suivi?id=7)`, 'citation copiée');
    check('menu de page : « Copier la sélection en citation » (texte, titre et adresse de la page, sans pistage)', true);
    await clipboard.writeText(clip);
    const img = menu({ mediaType: 'image', srcURL: base + '/image.png' });
    check('menu de page, image : ouvrir, copier, copier l’adresse, enregistrer', labels(img).join('|') === ['ctx.openImage', 'ctx.copyImage', 'ctx.copyImageUrl', 'ctx.saveImage', 'ctx.inspect'].map((k) => t(k)).join('|'), labels(img).join('|'));
    const vid = menu({ mediaType: 'video', srcURL: base + '/film.mp4' });
    check('menu de page, vidéo : image dans l’image, copier l’adresse', labels(vid).join('|') === [t('ctx.pip'), t('ctx.copyVideoUrl'), t('ctx.pipAuto', { site: '127.0.0.1' }), t('ctx.inspect')].join('|'), labels(vid).join('|'));
    const pageMenu = menu({});
    check('menu de page, page : précédent, suivant, actualiser, copier l’adresse, enregistrer, imprimer, traduire, inspecter', labels(pageMenu).join('|') === ['ctx.back', 'ctx.forward', 'ctx.reload', 'edit.copyUrl', 'file.savePage', 'file.print', 'ctx.translate', 'ctx.inspect'].map((k) => t(k)).join('|'), labels(pageMenu).join('|'));
    const opened = [];
    const newTab = w.newTab;
    w.newTab = (url, opts) => { opened.push([url, opts]); };
    item(pageMenu, 'ctx.translate').click();
    w.newTab = newTab;
    check('menu de page : « Traduire la page » ouvre la page traduite dans un nouvel onglet, à côté', opened.length === 1 && opened[0][0] === `https://translate.google.com/translate?sl=auto&tl=${store.state.settings.lang === 'en' ? 'en' : 'fr'}&u=${encodeURIComponent(d.tabs[P.id].url)}` && opened[0][1].after === P.id && w.translate('file:///etc/passwd') === undefined, JSON.stringify(opened));

    // Barre d'outils : clic droit
    const full = store.state.settings.showFullUrl;
    const tb = w.toolbarMenuTemplate();
    check('clic droit sur la barre d’outils : adresse entière, copier, partager, masquer', labels(tb).join('|') === ['tb.showFullUrl', 'edit.copyUrl', 'edit.copyUrlMarkdown', ...(process.platform === 'darwin' ? ['tb.share'] : []), 'view.hideToolbar'].map((k) => t(k)).join('|'), labels(tb).join('|'));
    item(tb, 'tb.showFullUrl').click();
    const flipped = store.state.settings.showFullUrl;
    item(w.toolbarMenuTemplate(), 'tb.showFullUrl').click();
    check('barre d’outils : « Afficher l’adresse entière » se coche et se décoche', flipped === !(full !== false) && store.state.settings.showFullUrl === (full !== false) && w.toolbarMenuTemplate()[0].checked === (full !== false));
    commands.setSetting('showToolbar', true);
    await until(() => ui('document.body.classList.contains("toolbar")'), 'barre d’outils affichée');
    const asked = [];
    const popup = w.popup;
    w.popup = (tpl) => asked.push(labels(tpl)[0]);
    await ui(`document.getElementById('toolbar').dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true }))`);
    await until(() => asked.length === 1, 'menu de la barre d’outils demandé');
    w.popup = popup;
    check('la barre d’outils demande son menu au clic droit', asked[0] === t('tb.showFullUrl'));
    commands.setSetting('showToolbar', false);

    // Toujours au premier plan
    const top0 = w.win.isAlwaysOnTop();
    w.run('stayOnTop');
    const top1 = w.win.isAlwaysOnTop();
    w.run('stayOnTop');
    check('« Toujours au premier plan » : la fenêtre passe au-dessus des autres, puis revient', top0 === false && top1 === true && w.win.isAlwaysOnTop() === false);

    // Raccourcis : ⌃`, ⌘← / ⌘→, source et outils de développement
    const fake = () => ({ prevented: false, preventDefault() { this.prevented = true; } });
    const ev = fake();
    w.onInput(ev, { type: 'keyDown', key: '`', code: 'Backquote', control: true }, false, pwc);
    check('⌃` : onglets récents, comme ⌃Tab', !!w.switcher && w.modalMode === 'switcher' && ev.prevented);
    w.hideModal();
    pwc.loadURL(base + '/liens');
    await until(() => d.tabs[P.id].title === 'Liens' && !rt.loading, 'seconde page dans l’historique');
    if (process.platform === 'darwin') {
      w.onInput(fake(), { type: 'keyDown', key: 'ArrowLeft', meta: true }, false, pwc);
      await until(() => d.tabs[P.id].title === 'Page suivi', '⌘← : page précédente');
      w.onInput(fake(), { type: 'keyDown', key: 'ArrowRight', meta: true }, false, pwc);
      await until(() => d.tabs[P.id].title === 'Liens' && !rt.loading, '⌘→ : page suivante');
      check('⌘← / ⌘→ hors d’un champ de saisie : page précédente, suivante', true);
      await pwc.executeJavaScript('document.getElementById("champ").focus(); true');
      const moved = await w.arrowNav(pwc, -1);
      check('⌘← dans un champ de saisie : la page ne change pas (la touche déplace le curseur)', moved === false && d.tabs[P.id].title === 'Liens');
      w.onInput(fake(), { type: 'keyDown', key: 'ArrowLeft', meta: true, shift: true }, false, pwc);
      w.onInput(fake(), { type: 'keyDown', key: 'ArrowLeft', meta: true }, true, null);
      await sleep(150);
      check('⇧⌘← (sélection) et touches venues de l’interface : sans effet sur la page', d.tabs[P.id].title === 'Liens');
    }
    w.run('source');
    const src = w.activeId;
    check('⌥⌘U : le code source s’ouvre dans un nouvel onglet', src !== P.id && d.tabs[src].url === 'view-source:' + base + '/liens');
    w.close(src, { silent: true, ask: false });
    w.activate(P.id);
    const acc = (name) => require('../src/main/shortcuts').accelOf(name);
    check('⌥⌘I, ⌥⌘C, ⌥⌘J : outils de développement, inspecteur, console (au menu, avec leur raccourci)', ['devtools', 'inspect', 'console', 'source'].every((n) => !!acc(n) && !!Menu.getApplicationMenu() && (function find(m) { return m.items.some((it) => it.accelerator === acc(n) || (it.submenu && find(it.submenu))); })(Menu.getApplicationMenu())));
    w.close(P.id, { silent: true, ask: false });
  }


  // === Menus : partage, volets ; enregistrer, imprimer ; vidéo en image dans l'image ===
  {
    const fs = require('fs');
    const os = require('os');
    const path = require('path');
    const { dialog } = require('electron');
    const menuHas = (key) => (function find(m) { return m.items.some((it) => it.label === t(key) || (it.submenu && find(it.submenu))); })(Menu.getApplicationMenu());
    const V = await open('/video', 'Vidéo');
    const vrt = win.live.get(V);
    require('../src/main/menu').refresh(true);
    check('barre de menus : « Agrandir ce volet », « Séparer tous les onglets… »' + (process.platform === 'darwin' ? ', « Partager… »' : ''), ['view.expandSplit', 'view.separateAll', ...(process.platform === 'darwin' ? ['tb.share'] : [])].every(menuHas), ['view.expandSplit', 'view.separateAll', 'tb.share'].filter((k) => !menuHas(k)).join());
    // Enregistrer la page (⇧⌘S)
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'orbe-page-'));
    const file = path.join(tmp, 'page.html');
    const save = dialog.showSaveDialog;
    let proposed = '';
    dialog.showSaveDialog = async (win0, opts) => { proposed = path.basename(opts.defaultPath); return { canceled: false, filePath: file }; };
    await w.run('savePage');
    await until(() => fs.existsSync(file) && fs.statSync(file).size > 50, 'page enregistrée');
    dialog.showSaveDialog = save;
    check('⇧⌘S : la page est enregistrée dans le fichier choisi, nommé d’après son titre', proposed === 'Vidéo.html' && /<title>Vidéo<\/title>/.test(fs.readFileSync(file, 'utf8')));
    fs.rmSync(tmp, { recursive: true, force: true });
    // Imprimer (⌘P) : la demande part bien à la page affichée (la boîte du système n'est pas ouverte ici).
    let printed = 0;
    const print = vrt.wc.print;
    vrt.wc.print = () => { printed += 1; };
    w.run('print');
    vrt.wc.print = print;
    check('⌘P : l’impression est demandée à la page affichée', printed === 1);
    // Image dans l'image depuis le menu de la vidéo
    const vmenu = w.pageMenuTemplate(vrt, { x: 100, y: 90, mediaType: 'video', srcURL: '' });
    check('menu d’une vidéo sans adresse propre (flux) : image dans l’image seulement', labels(vmenu).join('|') === [t('ctx.pip'), t('ctx.pipAuto', { site: '127.0.0.1' }), t('ctx.inspect')].join('|'), labels(vmenu).join('|'));
    if (!env.vivant) {
      ignorer('menu d’une vidéo : « Image dans l’image » la détache, une seconde fois la ramène', env.muet || env.raison);
    } else {
      await vrt.wc.executeJavaScript('start()', true);
      await until(() => vrt.wc.executeJavaScript('document.getElementById("v").readyState > 2 && document.getElementById("v").videoWidth > 0'), 'vidéo en lecture');
      const pip = require('../src/main/pip');
      const style0 = store.state.settings.pipStyle;
      store.state.settings.pipStyle = 'drift';
      item(vmenu, 'ctx.pip').click();
      await until(() => pip.session && pip.session.rt === vrt && pip.session.meta, 'vidéo en image dans l’image');
      const marked = await vrt.wc.executeJavaScript('document.getElementById("v").hasAttribute("data-drift-pip")');
      item(vmenu, 'ctx.pip').click();
      await until(() => !pip.session, 'vidéo revenue dans la page');
      store.state.settings.pipStyle = style0;
      check('menu d’une vidéo : « Image dans l’image » montre la vidéo cliquée dans la fenêtre de Drift, une seconde fois la referme', marked && vrt.pip === false);
    }
    w.close(V, { silent: true, ask: false });
  }

  // === Session: every normal window comes back (ONG-22) ======================
  {
    w.switchSpace(space.id);
    const P = await open('/p/p', 'Page p');
    const Q = await open('/p/q', 'Page q'); // active in w; P is active in no window
    // Save of two windows.
    const w2 = new OrbeWindow();
    w2.win.setBounds({ x: 40, y: 60, width: 800, height: 560 });
    w2.remember();
    const iw = new OrbeWindow({ incognito: true });
    const list = store.state.windows;
    check('session: every normal window is saved, in opening order, with its own Space, tabs and place (private window left out)',
      list.length === OrbeWindow.all.filter((x) => x.shared && !x.gone).length && list.indexOf(w.entry) >= 0 && list.indexOf(w.entry) < list.indexOf(w2.entry) && !iw.entry
      && w.entry.spaceId === space.id && w.entry.activeBySpace[space.id] === Q && w2.entry.spaceId === w2.spaceId && w2.spaceId !== space.id
      && JSON.stringify(w2.entry.bounds) === JSON.stringify(w2.win.getBounds()) && w2.entry.fullScreen === false,
      JSON.stringify({ list, w: w.entry, w2: w2.entry }));
    check('session: state.window still holds the first window only (an older Drift reads it)', store.state.window.spaceId === space.id && store.state.window.activeBySpace === w.activeBySpace);

    // Restore of two windows, as startup does (main.js): both saved on the same tab.
    const e1 = { bounds: { x: 60, y: 80, width: 800, height: 560 }, spaceId: space.id, activeBySpace: { [space.id]: P }, sidebarVisible: false, fullScreen: true };
    const e2 = { bounds: { x: -30000, y: -30000, width: 760, height: 520 }, spaceId: space.id, activeBySpace: { [space.id]: P }, sidebarVisible: true, fullScreen: 'yes', focused: true };
    const enter0 = win.hooks.enterFullScreen;
    const entered = [];
    win.hooks.enterFullScreen = (bw) => { entered.push(bw); };
    const { BaseWindow } = require('electron');
    const focus0 = BaseWindow.prototype.focus;
    const refocused = [];
    BaseWindow.prototype.focus = function () { refocused.push(this); };
    const [r1, r2] = OrbeWindow.reopening({ settings: {}, windows: [e1, e2] }).map((o) => OrbeWindow.open(o));
    win.hooks.enterFullScreen = enter0;
    await sleep(50);
    BaseWindow.prototype.focus = focus0;
    check('session: a window full screen at quit comes back full screen; a garbled flag does not count', entered.length === 1 && entered[0] === r1.win, entered.length);
    check('session: the window focused at quit is focused again once all are open', refocused.includes(r2.win) && !refocused.includes(r1.win));
    r1.win.emit('focus');
    check('session: focusing a normal window marks it, and only it, for the next launch', e1.focused === true && e2.focused === false && w.entry.focused === false);
    const inside = (b) => screen.getAllDisplays().some(({ workArea: a }) => b.x >= a.x && b.y >= a.y && b.x + b.width <= a.x + a.width && b.y + b.height <= a.y + a.height);
    check('session: a saved window reopens with its place, Space, active tab and sidebar, and stays in the list',
      r1.entry === e1 && r1.spaceId === space.id && r1.activeId === P && r1.sidebarVisible === false && r1.win.getSize().join('x') === '800x560' && win.live.get(P).owner === r1
      && store.state.windows.slice(-2).every((e, i) => e === [e1, e2][i]),
      JSON.stringify({ space: r1.spaceId, active: r1.activeId, side: r1.sidebarVisible, size: r1.win.getSize() }));
    check('session: a tab is live in one window only (the later window shows its Space without it); a window saved off-screen comes back onto a display',
      r2.spaceId === space.id && r2.activeId === null && r2.sidebarVisible === true && inside(r2.win.getBounds()),
      JSON.stringify({ active: r2.activeId, bounds: r2.win.getBounds() }));

    // Close vs quit.
    r2.win.close();
    await until(() => !OrbeWindow.all.includes(r2), 'window closed');
    check('session: a window closed (not quitting) leaves the list', !store.state.windows.includes(e2) && store.state.windows.includes(e1));
    const quit = win.hooks.quitState;
    quit.quitting = true;
    try {
      r1.win.close();
      await until(() => !OrbeWindow.all.includes(r1), 'window closed while quitting');
      check('session: quitting keeps every window in the list, those already closed too', store.state.windows.includes(e1) && store.state.windows.includes(w2.entry));
    } finally { quit.quitting = false; }
    w2.remember();
    check('session: quit called off, the next save drops windows the quit had closed', !store.state.windows.includes(e1) && store.state.windows.includes(w2.entry));

    // Upgrade from a state saved before the list existed.
    const old = store.normalize({ window: { bounds: { x: 10, y: 30, width: 900, height: 600 }, spaceId: 'x', welcomed: true } });
    check('session: older state (no list): one window from state.window, as before; same with the setting off; unreadable entries dropped',
      Array.isArray(old.windows) && !old.windows.length && old.window.welcomed === true && JSON.stringify(OrbeWindow.reopening(old)) === '[{}]'
      && JSON.stringify(OrbeWindow.reopening({ settings: { restoreSession: false }, windows: [e1, e2] })) === '[{}]'
      && store.normalize({ windows: [null, 3, [], { spaceId: 'a' }] }).windows.length === 1,
      JSON.stringify(old.windows));

    for (const x of [w2, iw]) x.win.close();
    await until(() => !OrbeWindow.all.includes(w2) && !OrbeWindow.all.includes(iw), 'windows closed');
  }

  // === Ménage ================================================================
  for (const id of [...space.today]) w.close(id, { silent: true, ask: false });
  w.switchSpace(home);
  w.removeSpace(space.id);
  w.layout();
  w.changed();
  server.close();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
