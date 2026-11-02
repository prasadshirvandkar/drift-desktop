// « Oublier ce site » : tout ce que Drift et le site ont gardé de lui, sous-domaines
// compris (journal.fr, www.journal.fr, abo.journal.fr…) : cookies, stockage (local,
// IndexedDB, service workers, caches), autorisations, exception de certificat et
// pages de l'historique. Les mots de passe enregistrés restent : ils ont leur gestionnaire.
const { dialog } = require('electron');
const adblock = require('./adblock');
const permissions = require('./permissions');
const { store } = require('./store');

const t = (key, vars) => store.t(key, null, vars);
const STORAGES = ['localstorage', 'indexdb', 'serviceworkers', 'cachestorage', 'filesystem', 'websql'];
const hooks = { confirm: null }; // pour les tests

const siteOf = (host) => adblock.registrableDomain(host) || host;
const onSite = (host, site) => !!host && (host === site || host.endsWith('.' + site));

// Les origines connues du site : la page, et celles de l'historique.
function originsOf(site, pageUrl) {
  const out = new Set();
  const add = (u) => { try { const x = new URL(u); if (/^https?:$/.test(x.protocol) && onSite(x.hostname, site)) out.add(x.origin); } catch {} };
  add(pageUrl);
  for (const h of Object.values(store.state.history || {})) if (h && h.url) add(h.url);
  // Les deux protocoles de la racine et de www, même jamais visités ainsi.
  for (const p of ['https', 'http']) for (const h of [site, 'www.' + site]) out.add(`${p}://${h}`);
  return [...out];
}

// Efface ; rend { site, cookies, origins, pages }.
async function forget(ses, pageUrl, { history = true } = {}) {
  const host = adblock.hostOf(pageUrl);
  if (!host) return null;
  const site = siteOf(host);
  let cookies = 0;
  for (const c of await ses.cookies.get({}).catch(() => [])) {
    const d = String(c.domain || '').replace(/^\./, '');
    if (!onSite(d, site)) continue;
    const url = `${c.secure ? 'https' : 'http'}://${d}${c.path || '/'}`;
    await ses.cookies.remove(url, c.name).catch(() => {});
    cookies += 1;
  }
  const origins = originsOf(site, pageUrl);
  for (const origin of origins) {
    await ses.clearStorageData({ origin, storages: STORAGES }).catch(() => {});
    permissions.reset(ses, origin, '*');
  }
  try { require('./certs').revoke(ses, pageUrl); } catch {}
  let pages = 0;
  if (history) {
    const urls = Object.values(store.state.history || {}).filter((h) => h && onSite(adblock.hostOf(h.url || ''), site)).map((h) => h.url);
    pages = require('./history').remove(urls);
  }
  return { site, cookies, origins: origins.length, pages };
}

// Depuis le panneau du site ou la barre de commande : confirmation, puis rechargement.
async function forgetActive(w) {
  const wc = w && w.activeWc;
  const url = wc && !wc.isDestroyed() ? wc.getURL() : '';
  const host = adblock.hostOf(url);
  if (!host || !/^https?:/i.test(url)) return null;
  const site = siteOf(host);
  const opts = { type: 'warning', message: t('forget.title', { site }), detail: t('forget.detail'), buttons: [t('forget.ok'), t('pw.cancel')], defaultId: 1, cancelId: 1 };
  const answer = hooks.confirm ? await hooks.confirm(opts) : (await dialog.showMessageBox(w.win, opts)).response;
  if (answer !== 0) return null;
  const done = await forget(wc.session, url, { history: !w.incognito });
  if (!wc.isDestroyed()) wc.reloadIgnoringCache();
  w.toast(t('forget.done', { site }));
  return done;
}

module.exports = { forget, forgetActive, originsOf, hooks };
