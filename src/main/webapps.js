// Sites installés comme des apps (commande « Installer ce site comme app »).
// L'installation écrit dans ~/Applications/Drift Apps un petit lanceur « <Nom>.app »
// (Launchpad, Spotlight, Dock) : un script qui ouvre Drift avec `--drift-app=<id>`.
// Drift ouvre alors le site dans sa propre fenêtre, sans barre latérale ni barre
// d'adresse, avec la session du profil (connexions, mots de passe, clés d'accès).
// Un lien vers un autre site s'ouvre dans Drift, pas dans l'app.
// Supprimer l'app : mettre son lanceur à la Corbeille ; Drift l'oublie alors à la
// prochaine demande d'ouverture.
const { app, BrowserWindow, nativeImage, shell } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { store, uid } = require('./store');

const t = (key, vars) => store.t(key, null, vars);
const hooks = { dir: null, open: null }; // pour les tests : dossier des lanceurs, ouverture d'un lien
const windows = new Map(); // id de l'app -> BrowserWindow
let list = null;

const appsDir = () => hooks.dir || path.join(os.homedir(), 'Applications', 'Drift Apps');
const listFile = () => path.join(app.getPath('userData'), 'apps.json');
const siteOf = (url) => { try { return new URL(url).hostname.replace(/^www\./, ''); } catch { return ''; } };
const safeName = (s) => String(s || '').replace(/[/:\\\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 60) || 'App';
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function load() {
  if (list) return list;
  try { list = JSON.parse(fs.readFileSync(listFile(), 'utf8')).apps || []; } catch { list = []; }
  return list;
}
function save() {
  try { fs.writeFileSync(listFile(), JSON.stringify({ apps: list }, null, 1)); } catch (err) { console.error('[orbe] apps', err.code || err.message); }
}

// Ce que le lanceur exécute : l'app empaquetée par son identifiant, sinon (développement)
// le moteur avec le dossier du code.
function launchLine(id) {
  const arg = `--drift-app=${id}`;
  if (app.isPackaged) return `exec /usr/bin/open -n -b dev.drift.browser.mac --args ${arg}`;
  return `exec ${JSON.stringify(process.execPath)} ${JSON.stringify(app.getAppPath())} ${arg} >/dev/null 2>&1 &`;
}

function bundlePath(entry) {
  return path.join(appsDir(), `${safeName(entry.name)}.app`);
}

// Icône : PNG carré, mis en .icns par les outils du système (sips, iconutil).
function writeIcon(png, resources) {
  if (!png || !png.length) return false;
  const set = path.join(resources, 'app.iconset');
  fs.mkdirSync(set, { recursive: true });
  try {
    const src = path.join(set, 'source.png');
    fs.writeFileSync(src, png);
    for (const n of [16, 32, 128, 256, 512]) {
      execFileSync('sips', ['-z', String(n), String(n), src, '--out', path.join(set, `icon_${n}x${n}.png`)], { stdio: 'ignore' });
      execFileSync('sips', ['-z', String(n * 2), String(n * 2), src, '--out', path.join(set, `icon_${n}x${n}@2x.png`)], { stdio: 'ignore' });
    }
    fs.unlinkSync(src);
    execFileSync('iconutil', ['-c', 'icns', set, '-o', path.join(resources, 'app.icns')], { stdio: 'ignore' });
    return true;
  } catch { return false; } finally { fs.rmSync(set, { recursive: true, force: true }); }
}

function writeBundle(entry, png) {
  const dir = bundlePath(entry);
  fs.rmSync(dir, { recursive: true, force: true });
  const contents = path.join(dir, 'Contents');
  fs.mkdirSync(path.join(contents, 'MacOS'), { recursive: true });
  fs.mkdirSync(path.join(contents, 'Resources'), { recursive: true });
  const icon = writeIcon(png, path.join(contents, 'Resources'));
  fs.writeFileSync(path.join(contents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>${esc(entry.name)}</string>
  <key>CFBundleDisplayName</key><string>${esc(entry.name)}</string>
  <key>CFBundleIdentifier</key><string>dev.drift.app.${esc(entry.id)}</string>
  <key>CFBundleExecutable</key><string>launch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  ${icon ? '<key>CFBundleIconFile</key><string>app</string>' : ''}
  <key>LSUIElement</key><true/>
  <key>DriftApp</key><string>${esc(entry.url)}</string>
</dict></plist>
`);
  const script = path.join(contents, 'MacOS', 'launch');
  fs.writeFileSync(script, `#!/bin/sh\n# Drift app: ${entry.url.replace(/\n/g, '')}\n${launchLine(entry.id)}\n`, { mode: 0o755 });
  return dir;
}

// Icône du site : apple-touch-icon ou icône du manifeste, sinon l'icône de l'onglet.
async function siteIcon(wc) {
  try {
    const href = await wc.executeJavaScript(`(() => {
      const links = [...document.querySelectorAll('link[rel~="apple-touch-icon"], link[rel~="icon"]')];
      const size = (l) => Math.max(0, ...String(l.sizes || '').split(/\\s+/).map((s) => parseInt(s, 10) || 0));
      links.sort((a, b) => (b.rel.includes('apple') - a.rel.includes('apple')) || size(b) - size(a));
      return links[0] ? links[0].href : '';
    })()`, true);
    if (!/^https?:/i.test(href)) return null;
    const res = await wc.session.fetch(href);
    if (!res.ok) return null;
    const img = nativeImage.createFromBuffer(Buffer.from(await res.arrayBuffer()));
    return img.isEmpty() ? null : img.resize({ width: 512, height: 512, quality: 'best' }).toPNG();
  } catch { return null; }
}

// Installe un site : `wc` est l'onglet, pour son icône.
async function install({ name, url, wc, profile } = {}) {
  if (!/^https?:\/\//i.test(url || '')) return null;
  load();
  const entry = { id: uid(), name: safeName(name || siteOf(url)), url, profile: profile || 'default', at: Date.now() };
  // Même nom qu'une autre app : on la remplace.
  list = list.filter((x) => safeName(x.name) !== entry.name);
  const png = wc ? await siteIcon(wc) : null;
  try { entry.bundle = writeBundle(entry, png); } catch (err) { console.error('[orbe] apps', err.message); return null; }
  list.push(entry);
  save();
  return entry;
}

function uninstall(id) {
  load();
  const e = list.find((x) => x.id === id);
  if (!e) return false;
  list = list.filter((x) => x !== e);
  save();
  if (e.bundle && e.bundle.startsWith(appsDir())) shell.trashItem(e.bundle).catch(() => fs.rmSync(e.bundle, { recursive: true, force: true }));
  const win = windows.get(id);
  if (win && !win.isDestroyed()) win.close();
  return true;
}

// Ouvre une app : sa fenêtre si elle existe déjà.
function open(id) {
  const e = load().find((x) => x.id === id);
  if (!e) return null;
  if (e.bundle && !fs.existsSync(e.bundle)) { list = list.filter((x) => x !== e); save(); return null; }
  const had = windows.get(id);
  if (had && !had.isDestroyed()) { had.show(); had.focus(); return had; }
  const sessions = require('./sessions');
  const win = new BrowserWindow({
    width: 1100, height: 760, title: e.name, show: false, backgroundColor: '#0b1530',
    webPreferences: { session: sessions.profileSession(e.profile), sandbox: true, contextIsolation: true, nodeIntegrationInSubFrames: true },
  });
  windows.set(id, win);
  win.on('closed', () => windows.delete(id));
  const wc = win.webContents;
  const home = siteOf(e.url);
  const same = (url) => { const h = siteOf(url); return h === home || h.endsWith('.' + home) || home.endsWith('.' + h); };
  const elsewhere = (url) => (hooks.open ? hooks.open(url) : require('./window').OrbeWindow.primary ? require('./window').OrbeWindow.primary.newTab(url) : shell.openExternal(url));
  // Autre site : dans Drift ; même site : dans l'app.
  wc.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url) && !same(url)) { elsewhere(url); return { action: 'deny' }; }
    return /^https?:|^about:blank/i.test(url) ? { action: 'allow' } : { action: 'deny' };
  });
  wc.on('will-navigate', (ev, url) => { if (/^https?:/i.test(url) && !same(url)) { ev.preventDefault(); elsewhere(url); } });
  wc.on('page-title-updated', (ev, title) => { ev.preventDefault(); win.setTitle(title ? `${e.name} — ${title}` : e.name); });
  win.once('ready-to-show', () => win.show());
  wc.loadURL(e.url).catch(() => {});
  return win;
}

// `--drift-app=<id>` parmi des arguments (lancement, ou second lancement).
function fromArgv(argv) {
  const a = (argv || []).find((x) => typeof x === 'string' && x.startsWith('--drift-app='));
  return a ? a.slice('--drift-app='.length) : '';
}

module.exports = { install, uninstall, open, fromArgv, load, hooks, windows, appsDir, internals: { writeBundle, launchLine } };
