// Clés d'accès (src/main/passkeys.js) : choix du compte, et une clé créée puis utilisée
// de bout en bout avec l'authentificateur virtuel de Chromium (protocole de débogage).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/passkeys.js node scripts/dev.js --selftest
const http = require('http');
const { until } = require('./outils');

module.exports = async function passkeyTests(ctx) {
  const { first: w, win } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const pk = require('../src/main/passkeys');

  check('sans groupe du trousseau signé, Touch ID n’est pas configuré (les clés de sécurité restent)', process.env.DRIFT_WEBAUTHN_GROUP || (pk.state.touchID === false && pk.accessGroup() === ''));

  // Le choix du compte : le menu remplacé par une réponse pilotée.
  const ses = w.sessionFor(); // session du profil par défaut
  const saved = pk.hooks.choose;
  const ask = (accounts, answer) => new Promise((resolve) => {
    pk.hooks.choose = async () => answer;
    const e = { preventDefault() {} };
    ses.emit('select-webauthn-account', e, { relyingPartyId: 'exemple.fr', accounts, frame: null }, (...args) => resolve(args));
  });
  const accounts = [{ credentialId: 'aaa', name: 'ada@exemple.fr' }, { credentialId: 'bbb', name: 'bob@exemple.fr' }];
  const picked = await ask(accounts, 'bbb');
  const none = await ask(accounts, undefined);
  check('plusieurs comptes : le choisi est rendu, sinon la demande est annulée (un seul appel)', picked[0] === 'bbb' && none.length === 0, JSON.stringify([picked, none]));
  pk.hooks.choose = saved;

  // Bout en bout : création, puis connexion, avec une clé virtuelle.
  const server = http.createServer((req, res) => { res.setHeader('content-type', 'text/html'); res.end('<!doctype html><title>Clé</title><body>ok</body>'); });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://localhost:${server.address().port}/`;
  const tab = w.newTab(url);
  await until(() => win.live.get(tab.id) && !win.live.get(tab.id).loading && win.live.get(tab.id).wc.getURL() === url, 'page de la clé');
  const wc = win.live.get(tab.id).wc;
  try { wc.debugger.attach('1.3'); } catch {}
  await wc.debugger.sendCommand('WebAuthn.enable');
  await wc.debugger.sendCommand('WebAuthn.addVirtualAuthenticator', { options: { protocol: 'ctap2', transport: 'usb', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true } });
  const out = await wc.executeJavaScript(`(async () => {
    const rnd = (n) => crypto.getRandomValues(new Uint8Array(n));
    const made = await navigator.credentials.create({ publicKey: {
      rp: { name: 'Essai', id: 'localhost' }, user: { id: rnd(16), name: 'ada@exemple.fr', displayName: 'Ada' },
      challenge: rnd(32), pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
      authenticatorSelection: { residentKey: 'required', userVerification: 'required' } } });
    const got = await navigator.credentials.get({ publicKey: { challenge: rnd(32), rpId: 'localhost', userVerification: 'required' } });
    return { made: made.type, same: got.id === made.id };
  })().catch((e) => ({ error: e.name + ': ' + e.message }))`, true);
  check('une clé d’accès se crée puis sert à se connecter', out.made === 'public-key' && out.same === true, JSON.stringify(out));
  try { wc.debugger.detach(); } catch {}
  w.close(tab.id, { silent: true, ask: false });
  server.close();
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
