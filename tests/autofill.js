// Adresses et cartes (src/main/autofill.js, src/preload/page.js `startAutofill`).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/autofill.js node scripts/dev.js --selftest
// Les numéros de carte sont des numéros de test publiés (4242…, 5555…).
const http = require('http');
const { sleep, until } = require('./outils');

const CHECKOUT = `<!doctype html><meta charset="utf-8"><title>Commande</title><body style="font:16px sans-serif;padding:30px">
<form id="f" action="/fait" method="post">
  <input id="name" autocomplete="name"><br>
  <input id="line1" name="address1" placeholder="Street address"><br>
  <input id="zip" name="zip"><br>
  <input id="city" name="city"><br>
  <select id="country" name="country"><option value="">—</option><option value="FR">France</option><option value="US">United States</option></select><br>
  <input id="cc" autocomplete="cc-number"><br>
  <input id="exp" autocomplete="cc-exp" maxlength="5"><br>
  <input id="csc" autocomplete="cc-csc"><br>
  <button id="go">Payer</button>
</form></body>`;

module.exports = async function autofillTests(ctx) {
  const { first: w, store, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const af = require('../src/main/autofill');

  check('clé de Luhn : un numéro de test passe, un chiffre changé non', af.luhn('4242 4242 4242 4242') && !af.luhn('4242424242424243') && !af.luhn('1234'));
  const n = af.normalize('address', { name: 'Ada Lovelace', 'street-address': '12 rue des Fleurs\nBât. B', 'postal-code': '75011' });
  check('fiche complétée : prénom et nom, première et seconde ligne', n['given-name'] === 'Ada' && n['family-name'] === 'Lovelace' && n['address-line1'] === '12 rue des Fleurs' && n['address-line2'] === 'Bât. B');

  // Ni boîte de dialogue, ni Touch ID, ni menu natif en test : réponses pilotées.
  const saved = { ...af.hooks };
  const asked = [];
  let menu = null;
  let auth = 0;
  af.hooks.confirm = async (parent, opts) => { asked.push(opts); return 0; };
  af.hooks.authenticate = async () => { auth += 1; return true; };
  af.hooks.menu = (items) => { menu = items; };
  const before = af.internals.open() ? JSON.stringify(af.internals.data.value) : null;
  af.forgetProfile('default');

  await af.action('af:save', { kind: 'address', values: { name: 'Ada Lovelace', 'address-line1': '12 rue des Fleurs', 'postal-code': '75011', 'address-level2': 'Paris', country: 'France' } }, w);
  await af.action('af:save', { kind: 'card', values: { 'cc-number': '4242 4242 4242 4242', 'cc-exp-month': '7', 'cc-exp-year': '29', 'cc-name': 'Ada Lovelace' } }, w);
  const bad = await af.action('af:save', { kind: 'card', values: { 'cc-number': '4242424242424243' } }, w);
  const list = await af.action('af:list', null, w);
  check('af:save / af:list : une adresse, une carte masquée, un faux numéro refusé',
    list.addresses.length === 1 && list.cards.length === 1 && list.cards[0].label === 'Visa •••• 4242' && list.cards[0].sub.includes('07/29') && !JSON.stringify(list.cards).includes('42424242') && bad === false, JSON.stringify(list.cards));

  const server = http.createServer((req, res) => {
    res.setHeader('content-type', 'text/html; charset=utf-8');
    if (req.url === '/fait') return res.end('<!doctype html><title>Fait</title>ok');
    res.end(CHECKOUT);
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://127.0.0.1:${server.address().port}/commande`;
  const tab = w.newTab(url);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getURL() === url, 'page de commande');
  const wc = win.live.get(tab.id).wc;
  try { wc.debugger.attach('1.3'); await wc.debugger.sendCommand('Emulation.setFocusEmulationEnabled', { enabled: true }); } catch {}
  const js = (code) => wc.executeJavaScript(code, true);
  const click = async (sel) => {
    const p = await js(`(() => { const r = document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect(); return { x: Math.round(r.left + r.width / 2), y: Math.round(r.top + r.height / 2) }; })()`);
    wc.focus();
    for (const type of ['mouseDown', 'mouseUp']) wc.sendInputEvent({ type, x: p.x, y: p.y, button: 'left', clickCount: 1 });
  };
  const clickFor = async (sel, label) => {
    menu = null;
    let k = 0;
    await until(async () => { if (menu) return true; if (k++ % 25 === 0) { await js('document.activeElement && document.activeElement.blur(); 1'); await click(sel); } return false; }, label);
  };

  // Un focus() du script de la page n'ouvre rien.
  await js('document.getElementById("name").focus(); 1');
  await sleep(300);
  check('un focus() de la page n’ouvre pas la liste', menu === null);

  await clickFor('#name', 'liste des adresses');
  check('clic dans un champ d’adresse : l’adresse enregistrée, puis « Gérer… »', menu.length === 3 && menu[0].label.startsWith('Ada Lovelace') && menu[1].type === 'separator', JSON.stringify(menu.map((x) => x.label)));
  menu[0].click();
  await until(async () => (await js('document.getElementById("city").value')) === 'Paris', 'adresse remplie');
  const filled = await js('({ name: document.getElementById("name").value, line1: line1.value, zip: zip.value, country: country.value, cc: cc.value })');
  check('choix d’une adresse : nom, rue, code postal, ville et pays remplis, la carte non', filled.name === 'Ada Lovelace' && filled.line1 === '12 rue des Fleurs' && filled.zip === '75011' && filled.country === 'FR' && filled.cc === '', JSON.stringify(filled));

  await clickFor('#cc', 'liste des cartes');
  check('clic dans le numéro de carte : la carte masquée', menu[0].label.startsWith('Visa •••• 4242'), menu[0].label);
  menu[0].click();
  await until(async () => (await js('cc.value')) === '4242424242424242', 'carte remplie');
  const card = await js('({ exp: exp.value, csc: csc.value })');
  check('choix d’une carte : après authentification, numéro et échéance remplis, jamais le code de sécurité', auth === 1 && card.exp === '07/29' && card.csc === '', JSON.stringify(card));

  // Envoi d'une autre adresse : proposée à l'enregistrement, puis enregistrée.
  await js(`line1.value = '3 Elm Street'; zip.value = '90210'; city.value = 'Beverly Hills'; country.value = 'US'; cc.value = ''; exp.value = ''; document.getElementById('go').click(); 1`);
  await until(() => asked.length >= 1 && af.entries('default', 'address').length === 2, 'nouvelle adresse proposée');
  check('envoi d’une nouvelle adresse : proposée, puis enregistrée', asked[0].detail.includes('3 Elm Street') && af.entries('default', 'address')[0]['postal-code'] === '90210', asked[0].detail);

  // Réglage coupé : plus de liste.
  store.state.settings.autofill = false;
  await until(() => !win.live.get(tab.id).loading, 'page envoyée');
  await sleep(200);
  w.close(tab.id, { silent: true, ask: false });
  const t2 = w.newTab(url);
  await until(() => win.live.get(t2.id) && !win.live.get(t2.id).loading && win.live.get(t2.id).wc.getURL() === url, 'page de commande (2)');
  menu = null;
  const wc2 = win.live.get(t2.id).wc;
  wc2.focus();
  const p = await wc2.executeJavaScript('(() => { const r = document.getElementById("name").getBoundingClientRect(); return { x: Math.round(r.left + 5), y: Math.round(r.top + 5) }; })()');
  for (const type of ['mouseDown', 'mouseUp']) wc2.sendInputEvent({ type, x: p.x, y: p.y, button: 'left', clickCount: 1 });
  await sleep(500);
  check('réglage coupé : aucune liste', menu === null);
  store.state.settings.autofill = true;
  w.close(t2.id, { silent: true, ask: false });

  // Page de gestion.
  w.run('autofill');
  const page = Object.values(w.data.tabs).find((x) => x.url.startsWith('orbe://app/autofill.html'));
  const rt = page && win.live.get(page.id);
  await until(() => rt && !rt.wc.isLoading() && rt.wc.executeJavaScript('document.querySelectorAll("#addresses .line").length === 2 && document.querySelectorAll("#cards .line").length === 1'), 'page de gestion');
  await rt.wc.executeJavaScript('document.querySelector("#cards .x").click(); 1');
  await until(() => af.entries('default', 'card').length === 0, 'carte supprimée');
  check('page « Adresses et cartes » : les fiches, et la suppression d’une carte', page.internal === true);
  w.close(page.id, { silent: true, ask: false });

  server.close();
  Object.assign(af.hooks, saved);
  if (before) { af.internals.data.value = JSON.parse(before); }
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
