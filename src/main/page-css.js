// CSS ajouté par Drift aux pages des onglets ordinaires : bandeaux de cookies masqués
// et couleurs de l'Espace (`extraCss`, posé par panes.js). Inséré à chaque document,
// et remplacé quand les réglages qui en décident changent.
const hooks = { extraCss: () => '' };
const applied = new WeakMap(); // page -> clé du CSS inséré

async function apply(wc) {
  if (!wc || wc.isDestroyed()) return;
  const old = applied.get(wc);
  if (old) { applied.delete(wc); await wc.removeInsertedCSS(old).catch(() => {}); }
  if (wc.isDestroyed()) return;
  const css = hooks.extraCss(wc);
  if (!css.trim()) return;
  const key = await wc.insertCSS(css).catch(() => null);
  if (key && !wc.isDestroyed()) applied.set(wc, key);
}

// Nouveau document : le CSS du précédent est parti avec lui.
function navigated(wc) {
  applied.delete(wc);
}

module.exports = { hooks, apply, navigated };
