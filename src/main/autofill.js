// Adresses et cartes de paiement : remplissage des formulaires (réglage `autofill`).
// Les fiches sont chiffrées par le trousseau (safeStorage), par profil, dans
// « autofill.json » ; jamais en navigation privée. Le code de sécurité d'une carte
// n'est jamais enregistré, et une carte ne se remplit qu'après Touch ID (ou une
// confirmation) : src/main/passwords.js `authenticate`.
// La page signale le champ choisi (src/preload/page.js `startAutofill`, canal
// « orbe-af ») ; la liste est un menu natif sous le champ ; rien n'est rempli
// sans un choix. À l'envoi d'un formulaire, une nouvelle fiche est proposée.
const { app, ipcMain, safeStorage, dialog, Menu, BaseWindow } = require('electron');
const path = require('path');
const fs = require('fs');
const { store, uid } = require('./store');
const { boundsOf } = require('./motion');

const CHANNEL = 'orbe-af';
const MAX = 200; // fiches par profil et par sorte
const ADDRESS = ['name', 'given-name', 'family-name', 'organization', 'email', 'tel', 'street-address', 'address-line1', 'address-line2', 'address-level2', 'address-level1', 'postal-code', 'country'];
const CARD = ['cc-name', 'cc-number', 'cc-exp-month', 'cc-exp-year'];

const t = (key, vars) => store.t(key, null, vars);
const profiles = new WeakMap(); // session de profil -> identifiant du profil
const data = { file: null, value: null, status: 'closed' };
const hooks = { confirm: (parent, opts) => dialog.showMessageBox(parent, opts).then((r) => r.response), authenticate: null, menu: null }; // menu : pour les tests
let ipcReady = false;

const enabled = () => store.state.settings.autofill !== false;
const clean = (v, n = 200) => String(v == null ? '' : v).replace(/[\u0000-\u0009\u000b-\u001f]/g, ' ').trim().slice(0, n);
const digits = (s) => String(s || '').replace(/\D/g, '');

// Numéro de carte plausible : 12 à 19 chiffres, clé de Luhn juste.
function luhn(number) {
  const d = digits(number);
  if (d.length < 12 || d.length > 19) return false;
  let sum = 0;
  for (let i = 0; i < d.length; i++) {
    let n = Number(d[d.length - 1 - i]);
    if (i % 2) { n *= 2; if (n > 9) n -= 9; }
    sum += n;
  }
  return sum % 10 === 0;
}

function brand(number) {
  const d = digits(number);
  if (/^4/.test(d)) return 'Visa';
  if (/^(5[1-5]|2[2-7])/.test(d)) return 'Mastercard';
  if (/^3[47]/.test(d)) return 'Amex';
  if (/^6(011|5)/.test(d)) return 'Discover';
  return t('af.card');
}

// --- Stockage -----------------------------------------------------------------
function open() {
  if (data.status === 'open') return true;
  if (data.status === 'error' || !safeStorage.isEncryptionAvailable()) return false;
  if (!data.file) data.file = path.join(app.getPath('userData'), 'autofill.json');
  if (!fs.existsSync(data.file)) { data.value = { profiles: {} }; data.status = 'open'; return true; }
  try {
    const raw = JSON.parse(fs.readFileSync(data.file, 'utf8'));
    if (!raw || raw.orbe !== 'autofill') throw new Error('format');
    data.value = JSON.parse(safeStorage.decryptString(Buffer.from(raw.data, 'base64')));
    if (!data.value || !data.value.profiles) throw new Error('contenu');
    data.status = 'open';
    return true;
  } catch {
    // Illisible : on n'écrit plus rien, pour ne pas l'écraser.
    data.status = 'error';
    console.error('[orbe] fiches de remplissage illisibles');
    return false;
  }
}

function write() {
  if (data.status !== 'open') return false;
  const body = JSON.stringify({ orbe: 'autofill', version: 1, data: safeStorage.encryptString(JSON.stringify(data.value)).toString('base64') });
  const tmp = data.file + '.tmp';
  try {
    fs.writeFileSync(tmp, body, { mode: 0o600 });
    fs.renameSync(tmp, data.file);
    return true;
  } catch (err) {
    console.error('[orbe] fiches de remplissage : écriture impossible', err.code || '');
    try { fs.unlinkSync(tmp); } catch {}
    return false;
  }
}

function bucket(pid) {
  const all = data.value.profiles;
  if (!Object.hasOwn(all, pid)) all[pid] = { addresses: [], cards: [] };
  return all[pid];
}

function normalize(kind, v) {
  const out = {};
  for (const k of kind === 'card' ? CARD : ADDRESS) {
    const s = clean(v && v[k], k === 'street-address' ? 400 : 200);
    if (s) out[k] = s;
  }
  if (kind === 'card') {
    if (out['cc-number']) out['cc-number'] = digits(out['cc-number']);
    if (out['cc-exp-month']) out['cc-exp-month'] = String(Number(digits(out['cc-exp-month'])) || '').padStart(2, '0').slice(-2);
    if (out['cc-exp-year']) { const y = digits(out['cc-exp-year']); out['cc-exp-year'] = y.length === 2 ? '20' + y : y.slice(0, 4); }
  } else {
    // Nom entier et prénom/nom : chacun déduit de l'autre s'il manque.
    if (!out.name && (out['given-name'] || out['family-name'])) out.name = [out['given-name'], out['family-name']].filter(Boolean).join(' ');
    if (out.name && !out['given-name'] && !out['family-name']) {
      const parts = out.name.split(/\s+/);
      out['given-name'] = parts[0];
      if (parts.length > 1) out['family-name'] = parts.slice(1).join(' ');
    }
    if (!out['street-address'] && out['address-line1']) out['street-address'] = [out['address-line1'], out['address-line2']].filter(Boolean).join('\n');
    if (out['street-address'] && !out['address-line1']) {
      const [a, ...b] = out['street-address'].split(/\n/);
      out['address-line1'] = a;
      if (b.length) out['address-line2'] = b.join(' ');
    }
  }
  return out;
}

const usable = (kind, v) => (kind === 'card' ? luhn(v['cc-number']) : !!(v['street-address'] && (v.name || v['postal-code'] || v['address-level2'])));
const sameAs = (kind, a, b) => (kind === 'card' ? a['cc-number'] === b['cc-number'] : String(a['address-line1'] || '').toLowerCase() === String(b['address-line1'] || '').toLowerCase() && String(a['postal-code'] || '') === String(b['postal-code'] || ''));
const listOf = (b, kind) => (kind === 'card' ? b.cards : b.addresses);

// Ajoute ou remplace (même numéro de carte, même adresse) ; renvoie l'identifiant.
function save(pid, kind, values, id) {
  if (!open()) return null;
  const v = normalize(kind, values);
  if (!usable(kind, v)) return null;
  const list = listOf(bucket(pid), kind);
  const old = list.find((x) => (id ? x.id === id : sameAs(kind, x, v)));
  if (old) Object.assign(old, { ...v, id: old.id, updated: Date.now() });
  else { if (list.length >= MAX) return null; list.unshift({ ...v, id: uid(), updated: Date.now() }); }
  write();
  return old ? old.id : list[0].id;
}

function remove(pid, kind, id) {
  if (!open()) return false;
  const list = listOf(bucket(pid), kind);
  const i = list.findIndex((x) => x.id === id);
  if (i < 0) return false;
  list.splice(i, 1);
  write();
  return true;
}

function entries(pid, kind) {
  if (!open()) return [];
  return listOf(bucket(pid), kind);
}

// Ce qu'on montre (la liste du menu, la page de gestion) : jamais le numéro entier.
function publicEntry(kind, e) {
  if (kind === 'card') return { id: e.id, label: `${brand(e['cc-number'])} •••• ${e['cc-number'].slice(-4)}`, sub: [e['cc-name'], e['cc-exp-month'] && e['cc-exp-year'] ? `${e['cc-exp-month']}/${e['cc-exp-year'].slice(-2)}` : ''].filter(Boolean).join(' · ') };
  return { id: e.id, label: e.name || e['address-line1'], sub: [e['address-line1'], e['postal-code'], e['address-level2']].filter(Boolean).join(', '), values: e };
}

function forgetProfile(pid) {
  if (!open() || !Object.hasOwn(data.value.profiles, pid)) return;
  delete data.value.profiles[pid];
  write();
}

// --- Pages --------------------------------------------------------------------
function locate(wc) {
  for (const win of BaseWindow.getAllWindows()) {
    if (win.isDestroyed() || !win.contentView) continue;
    for (const view of win.contentView.children) if (view.webContents === wc) return { win, view };
  }
  return null;
}

const rectOf = (r) => { const n = (v) => (Number.isFinite(v) ? Math.max(-1e5, Math.min(1e5, v)) : 0); return r && typeof r === 'object' ? { x: n(r.x), y: n(r.y), h: Math.max(0, n(r.h)) } : null; };

async function fillWith(frame, kind, pid, id, parent) {
  const e = entries(pid, kind).find((x) => x.id === id);
  if (!e || frame.isDestroyed()) return false;
  if (kind === 'card') {
    const auth = hooks.authenticate || require('./passwords').internals.authenticate;
    if (!(await auth(t('af.authReason'), parent))) return false;
    if (frame.isDestroyed()) return false;
  }
  const values = { ...e };
  delete values.id;
  delete values.updated;
  frame.send(CHANNEL, { type: 'fill', kind, values });
  return true;
}

async function onFocus(e, msg, pid) {
  const kind = msg.kind === 'card' ? 'card' : 'address';
  const list = entries(pid, kind);
  if (!list.length) return;
  const wc = e.sender;
  const frame = e.senderFrame;
  const where = locate(wc);
  if (!where || !frame) return;
  const items = list.slice(0, 8).map((x) => {
    const p = publicEntry(kind, x);
    return { label: p.sub ? `${p.label} — ${p.sub}` : p.label, click: () => { fillWith(frame, kind, pid, x.id, where.win).catch(() => {}); } };
  });
  items.push({ type: 'separator' }, { label: t('af.manage'), click: () => openManager() });
  const b = boundsOf(where.view);
  const r = rectOf(msg.rect);
  const z = wc.getZoomFactor();
  const at = r && msg.main ? { x: Math.round(b.x + r.x * z), y: Math.round(b.y + (r.y + r.h) * z + 2) } : {};
  if (hooks.menu) return hooks.menu(items);
  Menu.buildFromTemplate(items).popup({ window: where.win, ...at });
}

// Formulaire envoyé : propose d'enregistrer une fiche nouvelle ou changée.
async function onSubmit(e, msg, pid) {
  if (!open()) return;
  const kind = msg.kind === 'card' ? 'card' : 'address';
  const v = normalize(kind, msg.values);
  if (!usable(kind, v)) return;
  const list = entries(pid, kind);
  const old = list.find((x) => sameAs(kind, x, v));
  if (old && Object.keys(v).every((k) => old[k] === v[k])) return;
  const where = locate(e.sender);
  const label = kind === 'card' ? `${brand(v['cc-number'])} •••• ${v['cc-number'].slice(-4)}` : [v.name, v['address-line1'], v['address-level2']].filter(Boolean).join(', ');
  const choice = await hooks.confirm(where && where.win, {
    type: 'question',
    message: t(kind === 'card' ? (old ? 'af.updateCard' : 'af.saveCard') : (old ? 'af.updateAddress' : 'af.saveAddress')),
    detail: label,
    buttons: [t('af.save'), t('af.notNow')],
    defaultId: 0,
    cancelId: 1,
  });
  if (choice === 0) save(pid, kind, v, old && old.id);
}

function onPageMessage(e, msg) {
  if (!msg || typeof msg !== 'object' || !enabled()) return;
  const pid = profiles.get(e.sender.session);
  if (!pid || !/^https?:/.test(e.senderFrame ? e.senderFrame.url : '')) return;
  // Une carte ne se remplit, ni ne s'enregistre, que sur une page chiffrée.
  if (msg.kind === 'card' && !/^https:|^http:\/\/(localhost|127\.0\.0\.1)[:/]/.test(e.senderFrame.url)) return;
  if (msg.type === 'focus') return onFocus(e, msg, pid);
  if (msg.type === 'submit') return onSubmit(e, msg, pid);
}

function attach(ses, profileId) {
  if (!ses || profiles.has(ses)) return;
  profiles.set(ses, profileId || 'default');
  if (ipcReady) return;
  ipcReady = true;
  ipcMain.on(CHANNEL, (e, msg) => { Promise.resolve(onPageMessage(e, msg)).catch(() => {}); });
}

// --- Gestion (src/renderer/autofill.html) ------------------------------------
function openManager() {
  const OrbeWindow = require('./window').OrbeWindow;
  const w = OrbeWindow.primary;
  if (w) w.openInternal('autofill.html');
}

function state(pid) {
  return {
    available: safeStorage.isEncryptionAvailable() && data.status !== 'error',
    addresses: entries(pid, 'address').map((x) => publicEntry('address', x)),
    cards: entries(pid, 'card').map((x) => publicEntry('card', x)),
  };
}

function profileOf(w) {
  return (w && w.space && w.space.profileId) || 'default';
}

async function action(name, a, w) {
  const pid = profileOf(w);
  switch (name) {
    case 'af:list': return state(pid);
    case 'af:save': return !!(a && save(pid, a.kind === 'card' ? 'card' : 'address', a.values, typeof a.id === 'string' ? a.id : undefined));
    case 'af:remove': return !!(a && remove(pid, a.kind === 'card' ? 'card' : 'address', String(a.id)));
    default: return undefined;
  }
}

module.exports = { attach, action, openManager, forgetProfile, hooks, save, remove, entries, luhn, normalize, internals: { data, open } };
