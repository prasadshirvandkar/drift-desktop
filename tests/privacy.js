// Réglages de confidentialité du réseau (src/main/privacy.js).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/privacy.js node scripts/dev.js --selftest
const http = require('http');
const { until } = require('./outils');

module.exports = async function privacyTests(ctx) {
  const { store, globalAction, first: w, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const privacy = require('../src/main/privacy');
  const saved = { ...store.state.settings };

  // --- DNS sécurisé ---
  const o = (m) => privacy.dnsOptions(m);
  check('DNS sécurisé : automatique, imposé chez un fournisseur, ou désactivé',
    o('auto').secureDnsMode === 'automatic' && o('cloudflare').secureDnsMode === 'secure' && o('cloudflare').secureDnsServers[0].startsWith('https://') && o('off').secureDnsMode === 'off');
  check('au lancement, le réglage est appliqué', privacy.applied.dns === (store.state.settings.secureDns || 'auto'), String(privacy.applied.dns));
  await globalAction('settings:set', { secureDns: 'quad9' });
  const set = privacy.applied.dns;
  await globalAction('settings:set', { secureDns: 'n’importe-quoi' });
  check('changement appliqué tout de suite ; une valeur inconnue est refusée', set === 'quad9' && store.state.settings.secureDns === 'quad9' && privacy.applied.dns === 'quad9');

  // --- HTTPS d'abord ---
  const up = (url, extra = {}) => privacy.upgrade({ resourceType: 'mainFrame', method: 'GET', url, ...extra });
  check('HTTPS d’abord : une page http:// part en https://, jamais une adresse locale, une image ou un POST',
    up('http://exemple.fr/a?b=1').redirectURL === 'https://exemple.fr/a?b=1' && !up('http://localhost:3000/') && !up('http://192.168.1.4/') && !up('http://routeur/') && !up('http://exemple.org/', { resourceType: 'image' }) && !up('http://exemple.net/', { method: 'POST' }));
  privacy.upgraded.clear();
  // De bout en bout : un serveur http seul, pris pour un site public.
  const server = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>Clair</title>ok'); });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const host = 'clair.essai.localhost';
  const toasts = [];
  privacy.hooks.local = (h) => h !== host && /localhost|^127\./.test(h);
  privacy.hooks.toast = (wc, text) => toasts.push(text);
  const url = `http://${host}:${server.address().port}/page`;
  const tab = w.newTab(url);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getURL() === url, 'retour en http://');
  check('site sans HTTPS : essayé en https://, puis chargé en http:// avec un avertissement', privacy.plainOk.has(host) && toasts.length === 1 && toasts[0].includes(host), JSON.stringify(toasts));
  w.close(tab.id, { silent: true, ask: false });
  server.close();
  privacy.hooks.local = privacy.hooks.toast = null;
  privacy.plainOk.delete(host);
  await globalAction('settings:set', { httpsFirst: false });
  check('réglage coupé : plus de montée en https://', privacy.applied.httpsFirst === false);
  await globalAction('settings:set', { httpsFirst: saved.httpsFirst !== false });

  // --- Liens nettoyés ---
  const sx = (url, extra = {}) => privacy.stripped({ resourceType: 'mainFrame', method: 'GET', url, ...extra });
  check('liens nettoyés : utm_*, fbclid, gclid retirés, le reste gardé ; pas pour une image ni un POST',
    sx('https://exemple.fr/a?id=4&utm_source=x&fbclid=y#h') === 'https://exemple.fr/a?id=4#h' && sx('https://exemple.fr/a?gclid=1') === 'https://exemple.fr/a' && sx('https://exemple.fr/a?id=4') === null
      && sx('https://exemple.fr/a?utm_source=x', { resourceType: 'image' }) === null && sx('https://exemple.fr/a?utm_source=x', { method: 'POST' }) === null);
  check('une fiche Amazon garde son adresse en navigation', sx('https://www.amazon.fr/Livre-Truc/dp/B012345678/ref=x?utm_source=a&keywords=y') === 'https://www.amazon.fr/Livre-Truc/dp/B012345678/ref=x?keywords=y');
  const both = privacy.before({ resourceType: 'mainFrame', method: 'GET', url: 'http://exemple.fr/a?utm_medium=e&p=2' });
  check('une seule redirection pour le nettoyage et HTTPS d’abord', both && both.redirectURL === 'https://exemple.fr/a?p=2', JSON.stringify(both));
  privacy.upgraded.clear();
  const seenUrls = [];
  const ts = http.createServer((req, res) => { seenUrls.push(req.url); res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>Net</title>ok'); });
  await new Promise((r) => ts.listen(0, '127.0.0.1', r));
  const tagged = `http://127.0.0.1:${ts.address().port}/article?id=7&utm_source=lettre&fbclid=abc`;
  const tt = w.newTab(tagged);
  await until(() => win.live.get(tt.id) && !win.live.get(tt.id).loading && seenUrls.length, 'lien marqué');
  check('de bout en bout : le site reçoit l’adresse sans les marqueurs, l’onglet l’affiche ainsi', seenUrls[0] === '/article?id=7' && win.live.get(tt.id).wc.getURL().endsWith('/article?id=7'), JSON.stringify(seenUrls));
  w.close(tt.id, { silent: true, ask: false });
  ts.close();

  // --- Référent réduit ---
  check('référent : vers un autre site, l’origine seule ; vers le même site, inchangé',
    privacy.trimmed('https://journal.fr/article/42?q=secret', 'https://cdn.autre.net/x.js') === 'https://journal.fr/'
      && privacy.trimmed('https://journal.fr/article/42', 'https://img.journal.fr/a.png') === null && privacy.trimmed('https://journal.fr/', 'https://autre.net/') === null);
  const refs = [];
  const rs = http.createServer((req, res) => {
    refs.push({ path: req.url, ref: req.headers.referer || '' });
    res.setHeader('content-type', 'text/html');
    res.end(`<!doctype html><meta name="referrer" content="unsafe-url"><title>Réf</title><img src="http://localhost:${rs.address().port}/pixel.gif">`);
  });
  await new Promise((r) => rs.listen(0, '127.0.0.1', r));
  const rp = w.newTab(`http://127.0.0.1:${rs.address().port}/page/secrete?q=1`);
  await until(() => refs.some((x) => x.path === '/pixel.gif'), 'requête vers un autre site');
  const pix = refs.find((x) => x.path === '/pixel.gif');
  check('de bout en bout : même avec « unsafe-url », l’autre site ne reçoit que l’origine', pix.ref === `http://127.0.0.1:${rs.address().port}/`, pix.ref);
  w.close(rp.id, { silent: true, ask: false });
  rs.close();

  // --- WebRTC : candidats ICE d'une connexion locale ---
  const rtcPage = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>RTC</title>ok'); });
  await new Promise((r) => rtcPage.listen(0, '127.0.0.1', r));
  const gather = async () => {
    const t = w.newTab(`http://127.0.0.1:${rtcPage.address().port}/`);
    await until(() => win.live.get(t.id) && !win.live.get(t.id).loading, 'page WebRTC');
    const c = win.live.get(t.id).wc;
    const policy = c.getWebRTCIPHandlingPolicy();
    const list = await c.executeJavaScript(`new Promise((done) => {
      const pc = new RTCPeerConnection({ iceServers: [] }); const out = [];
      pc.createDataChannel('x');
      pc.onicecandidate = (e) => { if (!e.candidate) { pc.close(); done(out); } else out.push(e.candidate.candidate); };
      pc.createOffer().then((o) => pc.setLocalDescription(o));
      setTimeout(() => done(out), 3000);
    })`);
    w.close(t.id, { silent: true, ask: false });
    return { policy, list };
  };
  const priv = /\s(10\.\d+|192\.168|172\.(1[6-9]|2\d|3[01]))\.\d+\.\d+\s/;
  const prot = await gather();
  check('WebRTC : chaque page reçoit la règle « interface publique seulement », aucune IP privée parmi les candidats',
    prot.policy === 'default_public_interface_only' && !prot.list.some((c) => priv.test(c)), JSON.stringify(prot));
  await globalAction('settings:set', { webrtcProtect: false });
  const open = await gather();
  check('réglage coupé : règle par défaut', open.policy === 'default', open.policy);
  await globalAction('settings:set', { webrtcProtect: saved.webrtcProtect !== false });
  rtcPage.close();

  // --- Rebonds ---
  check('redirecteurs connus : la destination directement ; un lien ordinaire inchangé',
    privacy.unwrap('https://www.google.com/url?q=https%3A%2F%2Fexemple.fr%2Fa&sa=D') === 'https://exemple.fr/a'
      && privacy.unwrap('https://l.facebook.com/l.php?u=https%3A%2F%2Fexemple.fr%2F&h=AT0') === 'https://exemple.fr/'
      && privacy.unwrap('https://www.youtube.com/redirect?q=http://exemple.fr') === 'http://exemple.fr'
      && privacy.unwrap('https://www.google.com/search?q=https://exemple.fr') === null && privacy.unwrap('https://www.google.com/url?q=javascript:alert(1)') === null);
  check('sites du milieu d’une chaîne : ni le départ ni l’arrivée',
    JSON.stringify(privacy.bounced(['www.journal.fr', 'clic.traceur.net', 'r.regie.com', 'boutique.fr'], 'journal.fr', 'boutique.fr')) === '["traceur.net","regie.com"]');
  const bs = http.createServer((req, res) => {
    const p = bs.address().port;
    if (req.url === '/depart') { res.writeHead(302, { location: `http://rebond.localhost:${p}/r` }); return res.end(); }
    if (req.url === '/r') { res.writeHead(302, { location: `http://arrivee.localhost:${p}/fin`, 'set-cookie': 'pistage=1; Path=/' }); return res.end(); }
    res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>Fin</title>ok');
  });
  await new Promise((r) => bs.listen(0, '127.0.0.1', r));
  const bp = bs.address().port;
  const bses = w.sessionFor();
  privacy.bounce.delay = 50;
  const bt = w.newTab(`http://depart.localhost:${bp}/depart`);
  await until(() => win.live.get(bt.id) && !win.live.get(bt.id).loading && win.live.get(bt.id).wc.getURL().endsWith('/fin'), 'chaîne de redirections');
  await until(() => privacy.bounce.cleared.includes('rebond.localhost'), 'site traversé effacé');
  const leftover = await bses.cookies.get({ domain: 'rebond.localhost' });
  check('un site seulement traversé (jamais visité) : ses cookies effacés peu après', leftover.length === 0, JSON.stringify(leftover));
  w.close(bt.id, { silent: true, ask: false });
  privacy.bounce.delay = 30e3;
  bs.close();

  // --- Empreinte : la même image lue sur deux sites, puis sans protection ---
  const fpPage = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>FP</title>ok'); });
  await new Promise((r) => fpPage.listen(0, '127.0.0.1', r));
  const FP = `(() => { const c = document.createElement('canvas'); c.width = 220; c.height = 40; const x = c.getContext('2d');
    x.fillStyle = '#f60'; x.fillRect(10, 5, 120, 30); x.font = '18px Arial'; x.fillStyle = '#069'; x.fillText('Drift empreinte 😀', 4, 25);
    const a = c.toDataURL(); const b = c.toDataURL(); const gl = document.createElement('canvas').getContext('webgl');
    const dbg = gl && gl.getExtension('WEBGL_debug_renderer_info');
    return { a: a.length + ':' + a.slice(-60), same: a === b, cores: navigator.hardwareConcurrency, gpu: dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : '',
      native: HTMLCanvasElement.prototype.toDataURL.toString().includes('[native code]'), data: Array.from(x.getImageData(0, 0, 220, 40).data.slice(0, 4000)).join() }; })()`;
  const fpOn = async (host) => {
    const t = w.newTab(`http://${host}:${fpPage.address().port}/`);
    await until(() => win.live.get(t.id) && !win.live.get(t.id).loading, 'page empreinte');
    const r = await win.live.get(t.id).wc.executeJavaScript(FP);
    w.close(t.id, { silent: true, ask: false });
    return r;
  };
  const s1 = await fpOn('127.0.0.1');
  const s1b = await fpOn('127.0.0.1');
  const s2 = await fpOn('localhost');
  check('empreinte : le même site lit toujours la même image, un autre site une autre', s1.same && s1.a === s1b.a && s1.a !== s2.a && s1.data !== s2.data, JSON.stringify([s1.a, s2.a]));
  check('empreinte : 8 cœurs, GPU générique, fonctions toujours « natives »', s1.cores === 8 && (!s1.gpu || s1.gpu.startsWith('ANGLE (Apple, ANGLE Metal Renderer: Apple GPU')) && s1.native, JSON.stringify({ cores: s1.cores, gpu: s1.gpu }));
  await globalAction('settings:set', { fingerprintProtect: false });
  const o1 = await fpOn('127.0.0.1');
  const o2 = await fpOn('localhost');
  check('réglage coupé : les deux sites lisent la même image', o1.a === o2.a && o1.data === o2.data);
  await globalAction('settings:set', { fingerprintProtect: saved.fingerprintProtect !== false });
  fpPage.close();

  // --- Stockage tiers : Chromium le range par site principal (pas de code dans Drift ;
  // ce test garde la garantie si une version d'Electron venait à la perdre).
  const ps = http.createServer((req, res) => {
    res.setHeader('content-type', 'text/html');
    if (req.url.startsWith('/stock')) return res.end(`<!doctype html><script>(async () => {
      if (location.search.includes('w')) { localStorage.setItem('id', 'T1'); await caches.open('c').then((c) => c.put('/k', new Response('T1'))); }
      window.out = { ls: localStorage.getItem('id'), cache: await caches.open('c').then((c) => c.match('/k')).then((x) => (x ? x.text() : null)) };
    })();</script>`);
    res.end(`<!doctype html><iframe src="http://stock.localhost:${ps.address().port}/stock${req.url.includes('w') ? '?w' : ''}"></iframe>`);
  });
  await new Promise((r) => ps.listen(0, '127.0.0.1', r));
  const stored = async (top) => {
    const t = w.newTab(top);
    await until(() => win.live.get(t.id) && !win.live.get(t.id).loading && win.live.get(t.id).wc.mainFrame.frames[0], 'cadre de stockage');
    const f = win.live.get(t.id).wc.mainFrame.frames[0];
    await until(async () => f.executeJavaScript('!!window.out'), 'stockage lu');
    const o = await f.executeJavaScript('window.out');
    w.close(t.id, { silent: true, ask: false });
    return o;
  };
  const sp = ps.address().port;
  await stored(`http://127.0.0.1:${sp}/?w`);
  const sameTop = await stored(`http://127.0.0.1:${sp}/`);
  const otherTop = await stored(`http://autre-stock.localhost:${sp}/`);
  check('stockage tiers rangé par site : retrouvé sous le même site, invisible sous un autre (localStorage, Cache)',
    sameTop.ls === 'T1' && sameTop.cache === 'T1' && otherTop.ls === null && otherTop.cache === null, JSON.stringify({ sameTop, otherTop }));
  ps.close();

  // --- Cookies tiers : une page de 127.0.0.1 qui inclut un cadre de localhost (autre site) ---
  const seen = [];
  const srv = http.createServer((req, res) => {
    seen.push({ path: req.url, cookie: req.headers.cookie || '' });
    res.setHeader('content-type', 'text/html');
    if (req.url === '/cadre') { res.setHeader('set-cookie', 'pose=1; Path=/'); return res.end('<!doctype html><script>document.cookie = "js=1"; window.vu = document.cookie;</script>cadre'); }
    res.end(`<!doctype html><title>Hôte</title><iframe id="f" src="http://localhost:${srv.address().port}/cadre"></iframe>`);
  });
  await new Promise((r) => srv.listen(0, '127.0.0.1', r));
  const port = srv.address().port;
  const ses = w.sessionFor();
  await ses.cookies.set({ url: `http://localhost:${port}/`, name: 'deja', value: '1' });
  const hostUrl = `http://127.0.0.1:${port}/`;
  const t3 = w.newTab(hostUrl);
  await until(() => win.live.get(t3.id) && !win.live.get(t3.id).loading && seen.some((x) => x.path === '/cadre'), 'page avec un cadre tiers');
  const wc3 = win.live.get(t3.id).wc;
  const frame = wc3.mainFrame.frames[0];
  await until(async () => frame && (await frame.executeJavaScript('typeof window.vu')) === 'string', 'script du cadre');
  const inFrame = await frame.executeJavaScript('window.vu');
  const jar = (await ses.cookies.get({ url: `http://localhost:${port}/` })).map((c) => c.name).sort();
  const sent = seen.find((x) => x.path === '/cadre').cookie;
  check('cookies tiers : le cadre d’un autre site part sans cookie, n’en pose aucun, et document.cookie y est vide',
    sent === '' && inFrame === '' && jar.includes('deja') && !jar.includes('pose') && !jar.includes('js'), JSON.stringify({ sent, inFrame, jar }));
  w.close(t3.id, { silent: true, ask: false });
  seen.length = 0;
  const t4 = w.newTab(`http://localhost:${port}/direct`);
  await until(() => seen.some((x) => x.path === '/direct') && win.live.get(t4.id) && !win.live.get(t4.id).loading, 'site ouvert lui-même');
  const direct = seen.find((x) => x.path === '/direct');
  check('le même site ouvert dans l’onglet reçoit ses cookies', direct.cookie.includes('deja=1'), direct.cookie);
  w.close(t4.id, { silent: true, ask: false });
  await ses.cookies.remove(`http://localhost:${port}/`, 'deja');
  srv.close();

  // --- Global Privacy Control ---
  const gpcSeen = [];
  const g = http.createServer((req, res) => { gpcSeen.push(req.headers['sec-gpc'] || ''); res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>GPC</title>ok'); });
  await new Promise((r) => g.listen(0, '127.0.0.1', r));
  const gpcPage = async () => {
    const t = w.newTab(`http://127.0.0.1:${g.address().port}/?${Date.now()}`);
    await until(() => win.live.get(t.id) && !win.live.get(t.id).loading && gpcSeen.length, 'page GPC');
    const v = await win.live.get(t.id).wc.executeJavaScript('navigator.globalPrivacyControl');
    w.close(t.id, { silent: true, ask: false });
    return { header: gpcSeen.splice(0)[0], js: v };
  };
  const on = await gpcPage();
  await globalAction('settings:set', { globalPrivacyControl: false });
  const off = await gpcPage();
  check('Global Privacy Control : « Sec-GPC: 1 » et navigator.globalPrivacyControl, rien une fois coupé',
    on.header === '1' && on.js === true && off.header === '' && off.js !== true, JSON.stringify({ on, off }));
  await globalAction('settings:set', { globalPrivacyControl: saved.globalPrivacyControl !== false });
  g.close();

  await globalAction('settings:set', { secureDns: saved.secureDns || 'auto' });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
