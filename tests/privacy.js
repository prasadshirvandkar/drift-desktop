// Réglages de confidentialité du réseau (src/main/privacy.js).
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/privacy.js node scripts/dev.js --selftest
module.exports = async function privacyTests(ctx) {
  const { store, globalAction } = ctx;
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

  await globalAction('settings:set', { secureDns: saved.secureDns || 'auto' });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
