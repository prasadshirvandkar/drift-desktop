// Image dans l'image de Drift : une vidéo à la fois, montrée hors de son onglet.
//
// La page lit elle-même les images de sa vidéo (src/preload/pip.js) et les envoie,
// réduites, par un MessagePort à la fenêtre choisie dans les réglages (`pipStyle`) :
//   'drift'  : la fenêtre flottante de Drift (src/renderer/pip.html), qui les reçoit
//              directement de la page ;
//   'system' : la fenêtre d'image dans l'image de macOS, tenue par un petit programme
//              (native/pip.swift) à qui ce module passe les images.
// Le son reste dans l'onglet. Une vidéo que la page ne peut pas lire (protégée, venue
// d'un autre site, dans un cadre) passe dans l'image dans l'image de Chromium.
//
// Ouverture automatique en quittant un onglet vidéo (`pipTrigger` = 'auto', voir
// window.js `activate`), ou à la demande (⇧⌘P, menu d'une vidéo) dans tous les cas.
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { app, BrowserWindow, MessageChannelMain, screen } = require('electron');
const { store } = require('./store');

const FRAME_WIDTH = 720; // largeur des images envoyées par la page (px)
const DRIFT_WIDTH = 400; // largeur de la fenêtre de Drift à l'ouverture (pt)
const MARGIN = 16;

// Posés par main.js et window.js.
const env = { uiPreload: '', internal: '', trusted: null, toast: () => {}, activate: () => {}, chromium: () => {}, changed: () => {} };

let session = null;

const helperPath = () => (app.isPackaged ? path.join(path.dirname(process.execPath), 'drift-pip') : process.env.DRIFT_PIP || '');
const nativeAvailable = () => process.platform === 'darwin' && !!helperPath() && fs.existsSync(helperPath());
// Le lecteur du système est demandé mais absent (Drift fabriqué sans outils Swift) : celui de Drift.
const styleNow = () => (store.state.settings.pipStyle === 'system' && nativeAvailable() ? 'system' : 'drift');

const isOpenFor = (rt) => !!session && session.rt === rt;
const t = (k, v) => store.t(k, null, v);

// `auto` : ouverte en quittant l'onglet (elle se referme au retour) ; `mark` : la vidéo
// désignée par le menu d'une vidéo (attribut posé dans la page).
function open(owner, rt, { auto = false, mark = '' } = {}) {
  if (!rt || !rt.wc || rt.wc.isDestroyed()) return false;
  close();
  const s = { owner, rt, auto, style: styleNow(), meta: null, state: {}, offs: [] };
  session = s;
  rt.pip = true;
  const control = new MessageChannelMain();
  const frames = new MessageChannelMain();
  s.control = control.port2;
  s.frames = frames.port2;
  s.control.on('message', (e) => onControl(s, e.data || {}));
  s.control.on('close', () => { if (session === s) close(); });
  s.control.start();
  const on = (event, fn) => { rt.wc.on(event, fn); s.offs.push([event, fn]); };
  on('destroyed', () => { if (session === s) close(); });
  on('did-start-navigation', (d) => { if (session === s && d.isMainFrame && !d.isSameDocument) close(); });
  rt.wc.postMessage('drift-pip', { cmd: 'start', mark, maxWidth: FRAME_WIDTH, transfer: s.style === 'drift' }, [control.port1, frames.port1]);
  // Sans réponse (page qui n'est pas un site web, script absent) : l'image dans l'image de Chromium.
  s.timer = setTimeout(() => { if (session === s && !s.meta) fallback(s); }, 1500);
  env.changed();
  return true;
}

function onControl(s, m) {
  if (session !== s) return;
  if (m.type === 'error') {
    // Pas de vidéo dans la page : rien à montrer. Vidéo illisible pour la page : Chromium s'en charge.
    if (m.reason === 'none') { close(); if (!s.auto) env.toast(s.owner, t('pip.none')); } else fallback(s);
    return;
  }
  if (m.type === 'gone') { close(); return; }
  if (m.type === 'meta') {
    clearTimeout(s.timer);
    s.meta = { width: m.width, height: m.height, title: String(m.title || '').slice(0, 200) };
    if (s.style === 'system') startSystem(s); else startDrift(s);
    return;
  }
  if (m.type === 'state') {
    s.state = { paused: !!m.paused, time: Number(m.time) || 0, duration: Number(m.duration), width: m.width, height: m.height };
    if (s.win && !s.win.isDestroyed()) {
      s.win.webContents.send('pip', { paused: s.state.paused, title: s.meta && s.meta.title });
      if (s.meta && m.width && m.height && (m.width !== s.meta.width || m.height !== s.meta.height)) {
        s.meta.width = m.width;
        s.meta.height = m.height;
        s.win.setAspectRatio(m.width / m.height);
      }
    }
    if (s.helper) send(s, 2, Buffer.from(JSON.stringify(s.state)));
  }
}

// Ce que la page ne peut pas lire : l'image dans l'image de Chromium.
function fallback(s) {
  const { owner, rt } = s;
  close();
  if (!rt.wc.isDestroyed()) {
    rt.pip = true;
    env.chromium(rt, true);
    if (!s.auto) env.toast(owner, t('pip.chromium'));
  }
}

// --- Fenêtre flottante de Drift --------------------------------------------------------
function startDrift(s) {
  const ratio = s.meta.width / s.meta.height || 16 / 9;
  const owner = s.owner && s.owner.win && !s.owner.win.isDestroyed() ? s.owner.win : null;
  const area = (owner ? screen.getDisplayMatching(owner.getBounds()) : screen.getPrimaryDisplay()).workArea;
  const width = DRIFT_WIDTH;
  const height = Math.round(width / ratio);
  const win = new BrowserWindow({
    width, height,
    x: area.x + area.width - width - MARGIN,
    y: area.y + area.height - height - MARGIN,
    minWidth: 200, minHeight: 112,
    frame: false, transparent: false, backgroundColor: '#000000', hasShadow: true, roundedCorners: true,
    alwaysOnTop: true, skipTaskbar: true, fullscreenable: false, maximizable: false, minimizable: false,
    show: false, title: s.meta.title || 'Drift',
    webPreferences: { preload: env.uiPreload, sandbox: true, contextIsolation: true, backgroundThrottling: false },
  });
  s.win = win;
  win.setAspectRatio(ratio);
  win.setAlwaysOnTop(true, 'floating');
  win.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true });
  if (env.trusted) env.trusted.add(win.webContents);
  win.webContents.on('will-navigate', (e) => e.preventDefault());
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.once('did-finish-load', () => {
    if (session !== s || win.isDestroyed()) return;
    // Les images vont de la page à la fenêtre sans passer par ici.
    win.webContents.postMessage('drift-pip-port', null, [s.frames]);
    s.frames = null;
    win.webContents.send('pip', { paused: !!s.state.paused, title: s.meta.title });
    win.showInactive();
  });
  win.on('closed', () => { if (session === s) close(); });
  win.loadURL(env.internal + 'pip.html');
}

// --- Fenêtre du système (native/pip.swift) ---------------------------------------------------
function send(s, type, body) {
  const p = s.helper;
  if (!p || !p.stdin.writable) return false;
  const head = Buffer.alloc(8);
  head.writeUInt32LE(type, 0);
  head.writeUInt32LE(body.length, 4);
  p.stdin.write(head);
  return p.stdin.write(body);
}

function startSystem(s) {
  let p;
  try { p = spawn(helperPath(), [], { stdio: ['pipe', 'pipe', 'ignore'] }); } catch { s.style = 'drift'; startDrift(s); return; }
  s.helper = p;
  let busy = false; // l'entrée du programme est pleine : les images suivantes sont sautées
  p.stdin.on('drain', () => { busy = false; });
  p.stdin.on('error', () => {});
  let out = '';
  p.stdout.on('data', (d) => {
    out += d;
    let i;
    while ((i = out.indexOf('\n')) >= 0) {
      const line = out.slice(0, i);
      out = out.slice(i + 1);
      let ev = null;
      try { ev = JSON.parse(line); } catch { continue; }
      onSystemEvent(s, ev);
    }
  });
  p.on('exit', () => { if (session === s) close(); });
  s.frames.on('message', (e) => {
    const f = e.data || {};
    if (f.type !== 'frame' || !f.data) return;
    if (session === s && !busy) {
      const head = Buffer.alloc(8);
      head.writeUInt32LE(f.width, 0);
      head.writeUInt32LE(f.height, 4);
      busy = !send(s, 1, Buffer.concat([head, Buffer.from(f.data)]));
    }
    s.frames.postMessage({ type: 'ack' });
  });
  s.frames.start();
  send(s, 2, Buffer.from(JSON.stringify(s.state)));
}

function onSystemEvent(s, ev) {
  if (session !== s) return;
  if (ev.ev === 'play') command('play');
  else if (ev.ev === 'pause') command('pause');
  else if (ev.ev === 'skip') command('skip', { by: Number(ev.by) || 0 });
  else if (ev.ev === 'restore') backToTab();
  else if (ev.ev === 'failed') fallback(s);
  else if (ev.ev === 'stopped') close();
}

// --- Commandes ----------------------------------------------------------------------------
function command(cmd, extra = {}) {
  if (!session || !session.control) return;
  try { session.control.postMessage({ cmd, ...extra }); } catch {}
}

// L'onglet de la vidéo revient au premier plan ; l'image dans l'image se referme.
function backToTab() {
  if (!session) return;
  const { owner, rt } = session;
  close();
  if (owner && !owner.win.isDestroyed() && !rt.wc.isDestroyed()) {
    env.activate(owner, rt.id);
    if (owner.win.isMinimized()) owner.win.restore();
    owner.win.focus();
  }
}

function close() {
  const s = session;
  if (!s) return;
  session = null;
  clearTimeout(s.timer);
  if (!s.rt.wc.isDestroyed()) for (const [event, fn] of s.offs) s.rt.wc.off(event, fn);
  s.rt.pip = false;
  try { s.control.postMessage({ cmd: 'stop' }); } catch {}
  try { s.control.close(); } catch {}
  try { if (s.frames) s.frames.close(); } catch {}
  if (s.win && !s.win.isDestroyed()) s.win.destroy();
  if (s.helper) { send(s, 3, Buffer.alloc(0)); const p = s.helper; setTimeout(() => { if (p.exitCode === null) p.kill(); }, 2000).unref(); }
  env.changed();
}

// ⇧⌘P : referme l'image dans l'image ouverte, sinon y met la vidéo de l'onglet affiché.
function toggle(owner) {
  if (session) { close(); return 'closed'; }
  const rt = owner && owner.activeRt;
  if (rt && rt.pip) { env.chromium(rt, false); return 'closed'; } // repli de Chromium ouvert pour cet onglet
  if (!rt || rt.internal || !/^https?:/i.test(rt.wc.getURL())) { env.toast(owner, t('pip.none')); return 'none'; }
  open(owner, rt, { auto: false });
  return 'opened';
}

// Messages de la fenêtre de Drift (src/renderer/pip.html).
function action(name) {
  if (!session) return false;
  if (name === 'pip:toggle') command('toggle');
  else if (name === 'pip:back') backToTab();
  else if (name === 'pip:close') close();
  else if (name === 'pip:skipBack') command('skip', { by: -10 });
  else if (name === 'pip:skipForward') command('skip', { by: 10 });
  return true;
}

// Retour sur l'onglet d'une image dans l'image ouverte en le quittant : elle se referme.
function returned(rt) {
  if (session && session.rt === rt && session.auto) close();
}

module.exports = { env, open, close, toggle, action, returned, isOpenFor, nativeAvailable, get session() { return session; } };
