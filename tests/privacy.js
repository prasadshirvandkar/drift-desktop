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

  await globalAction('settings:set', { secureDns: saved.secureDns || 'auto' });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
