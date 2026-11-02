// Clés d'accès (WebAuthn, `navigator.credentials`).
// - Clés de sécurité USB / NFC : Chromium les gère seul.
// - Touch ID : Electron sert l'authentificateur de la plateforme une fois
//   `app.configureWebAuthn` appelé, avec un groupe du trousseau qui doit figurer dans
//   l'entitlement `keychain-access-groups` de l'app signée (scripts/build-mac.js le
//   pose quand DRIFT_TEAM_ID et DRIFT_PROVISION_PROFILE sont donnés, et l'écrit dans
//   Resources/webauthn.json). Les clés restent sur ce Mac, séparées par profil.
// - Plusieurs comptes pour un site : le choix se fait dans un menu natif
//   (`select-webauthn-account`).
const { app, Menu, BaseWindow } = require('electron');
const fs = require('fs');
const path = require('path');
const { store } = require('./store');
const platform = require('./platform');

const t = (key, vars) => store.t(key, null, vars);
const hooks = { choose: null }; // pour les tests : (rp, accounts) => credentialId | undefined
const state = { group: '', touchID: false, error: '' };
const attached = new WeakSet();

// Groupe du trousseau : celui écrit par la construction de l'app, ou DRIFT_WEBAUTHN_GROUP.
function accessGroup() {
  if (process.env.DRIFT_WEBAUTHN_GROUP) return process.env.DRIFT_WEBAUTHN_GROUP;
  try {
    const conf = JSON.parse(fs.readFileSync(path.join(process.resourcesPath, 'webauthn.json'), 'utf8'));
    return typeof conf.keychainAccessGroup === 'string' ? conf.keychainAccessGroup : '';
  } catch { return ''; }
}

// À appeler une fois l'app prête.
function configure() {
  if (!platform.isMac || typeof app.configureWebAuthn !== 'function') return state;
  state.group = accessGroup();
  if (!state.group) return state;
  try {
    app.configureWebAuthn({ touchID: { keychainAccessGroup: state.group, promptReason: t('pk.prompt') } });
    state.touchID = true;
  } catch (err) {
    state.error = String(err && err.message || err);
    console.error('[orbe] clés d’accès : Touch ID indisponible', state.error);
  }
  return state;
}

function windowOf(frame) {
  const wc = frame && frame.top ? require('electron').webContents.fromFrame(frame.top) : null;
  if (!wc) return null;
  for (const win of BaseWindow.getAllWindows()) {
    if (!win.isDestroyed() && win.contentView && win.contentView.children.some((v) => v.webContents === wc)) return win;
  }
  return null;
}

const labelOf = (a) => [a.displayName, a.name && a.name !== a.displayName ? a.name : ''].filter(Boolean).join(' — ') || t('pk.account');

async function choose(details) {
  const accounts = Array.isArray(details.accounts) ? details.accounts : [];
  if (hooks.choose) return hooks.choose(details.relyingPartyId, accounts);
  if (accounts.length === 1) return accounts[0].credentialId;
  return new Promise((resolve) => {
    let picked;
    const items = [
      { label: t('pk.choose', { site: details.relyingPartyId }), enabled: false },
      { type: 'separator' },
      ...accounts.slice(0, 20).map((a) => ({ label: labelOf(a), click: () => { picked = a.credentialId; } })),
    ];
    const win = windowOf(details.frame);
    // Le menu se ferme avant que le clic ne soit traité : on attend un tour.
    Menu.buildFromTemplate(items).popup({ ...(win ? { window: win } : {}), callback: () => setTimeout(() => resolve(picked), 0) });
  });
}

function attach(ses) {
  if (!ses || attached.has(ses)) return;
  attached.add(ses);
  ses.on('select-webauthn-account', (e, details, callback) => {
    e.preventDefault();
    let id;
    Promise.resolve(choose(details)).then((x) => { id = x; }, () => {}).finally(() => {
      // Toujours exactement un appel : sans lui la page attend pour toujours.
      try { if (id) callback(id); else callback(); } catch {}
    });
  });
}

module.exports = { configure, attach, choose, hooks, state, accessGroup };
