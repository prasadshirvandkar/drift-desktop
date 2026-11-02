#!/usr/bin/env node
// Builds Drift.app for macOS with no dependencies: copies the Electron engine,
// renames it, puts Drift's code inside and signs it locally.
//
//   npm run build               -> ~/.orbe-dev/dist/Drift.app
//   npm run dist                -> also Drift-<version>-mac-<arch>.dmg and .zip next to it
//   npm run build -- --install  -> also copies it to /Applications
//   npm run build -- --icon     -> regenerates the icon from the SVG first
//   npm run build -- --fuses    -> only re-checks the fuses of the built app
//
// Signing is ad hoc unless DRIFT_SIGN_IDENTITY names a "Developer ID
// Application" certificate: then the hardened runtime and
// scripts/entitlements.mac.plist apply (with DRIFT_TEAM_ID and DRIFT_PROVISION_PROFILE,
// also Touch ID passkeys), and if DRIFT_NOTARY_PROFILE names a
// `xcrun notarytool store-credentials` profile, the DMG is notarized and stapled.
//
// Build on a local disk: an app can't be signed or run from a network drive.
const { execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const dev = require('./dev');
const { cutFuses, checkFuses } = require('./fuses');

const pkg = require('../package.json');
const root = dev.root;
const args = process.argv.slice(2);
const out = path.join(dev.runtime, 'dist');
const appPath = path.join(out, 'Drift.app');
const contents = path.join(appPath, 'Contents');
const plist = path.join(contents, 'Info.plist');
const BUNDLE_ID = 'dev.drift.browser.mac';
const run = (cmd, a, opts) => execFileSync(cmd, a, { stdio: 'pipe', ...opts });

function plutil(key, type, value) {
  try { run('plutil', ['-replace', key, type, value, plist]); } catch { run('plutil', ['-insert', key, type, value, plist]); }
}

function makeIcon(cli) {
  const png = path.join(root, 'assets', 'icon.png');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'orbe-icon-'));
  const tmpPng = path.join(tmp, 'icon.png');
  run(process.execPath, [cli, path.join(root, 'scripts', 'make-icon.js'), tmpPng]);
  const set = path.join(tmp, 'orbe.iconset');
  fs.mkdirSync(set);
  for (const size of [16, 32, 128, 256, 512]) {
    run('sips', ['-z', String(size), String(size), tmpPng, '--out', path.join(set, `icon_${size}x${size}.png`)]);
    run('sips', ['-z', String(size * 2), String(size * 2), tmpPng, '--out', path.join(set, `icon_${size}x${size}@2x.png`)]);
  }
  run('iconutil', ['-c', 'icns', set, '-o', path.join(tmp, 'drift.icns')]);
  fs.copyFileSync(tmpPng, png);
  fs.copyFileSync(path.join(tmp, 'drift.icns'), path.join(root, 'assets', 'drift.icns'));
  console.log('Icon regenerated.');
}

// Electron fuses (scripts/fuses.js): cut before signing.
const framework = path.join(contents, 'Frameworks', 'Electron Framework.framework', 'Versions', 'A', 'Electron Framework');
if (args.includes('--fuses')) {
  // Only re-reads the app that is already built.
  checkFuses(framework);
  process.exit(0);
}

const cli = dev.ensure();
if (args.includes('--icon') || !fs.existsSync(path.join(root, 'assets', 'drift.icns'))) makeIcon(cli);

const electronApp = path.join(dev.runtime, 'node_modules', 'electron', 'dist', 'Electron.app');
if (!fs.existsSync(electronApp)) run(process.execPath, [cli, '--version']);

console.log('Copying the engine…');
fs.rmSync(appPath, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
run('ditto', [electronApp, appPath]);
fs.renameSync(path.join(contents, 'MacOS', 'Electron'), path.join(contents, 'MacOS', 'Drift'));

console.log('Installing Drift’s code…');
const resources = path.join(contents, 'Resources');
fs.rmSync(path.join(resources, 'default_app.asar'), { force: true });
fs.rmSync(path.join(resources, 'electron.icns'), { force: true });
const target = path.join(resources, 'app');
fs.mkdirSync(target);
fs.cpSync(path.join(root, 'src'), path.join(target, 'src'), { recursive: true });
fs.copyFileSync(path.join(root, 'package.json'), path.join(target, 'package.json'));
fs.copyFileSync(path.join(root, 'LICENSE'), path.join(target, 'LICENSE'));
fs.mkdirSync(path.join(target, 'assets'));
fs.copyFileSync(path.join(root, 'assets', 'blocklist.txt'), path.join(target, 'assets', 'blocklist.txt'));
fs.copyFileSync(path.join(root, 'assets', 'drift.icns'), path.join(resources, 'drift.icns'));
if (process.env.DRIFT_PIP) fs.copyFileSync(process.env.DRIFT_PIP, path.join(contents, 'MacOS', 'drift-pip'));
else console.log('No swiftc: building without macOS Picture in Picture (Drift’s own PiP window still works).');
if (process.env.DRIFT_AI) fs.copyFileSync(process.env.DRIFT_AI, path.join(contents, 'MacOS', 'drift-ai'));
else console.log('No on-device AI helper: Tidy will group tabs by site only.');

plutil('CFBundleName', '-string', 'Drift');
plutil('CFBundleDisplayName', '-string', 'Drift');
plutil('CFBundleExecutable', '-string', 'Drift');
plutil('CFBundleIdentifier', '-string', BUNDLE_ID);
plutil('CFBundleIconFile', '-string', 'drift.icns');
plutil('CFBundleShortVersionString', '-string', pkg.version);
plutil('CFBundleVersion', '-string', pkg.version);
plutil('LSApplicationCategoryType', '-string', 'public.app-category.productivity');
plutil('NSHumanReadableCopyright', '-string', 'Free software — MIT license. Based on Orbe.');
plutil('NSCameraUsageDescription', '-string', 'A website open in Drift wants to use your camera.');
plutil('NSMicrophoneUsageDescription', '-string', 'A website open in Drift wants to use your microphone.');
plutil('NSLocationUsageDescription', '-string', 'A website open in Drift wants to know your location.');
// Declares Drift as a web browser (http/https links and HTML files).
plutil('CFBundleURLTypes', '-json', JSON.stringify([{ CFBundleURLName: 'Web', CFBundleTypeRole: 'Viewer', CFBundleURLSchemes: ['http', 'https'] }]));
// Handoff: continue here a page opened on another device ("continue-activity" event).
plutil('NSUserActivityTypes', '-json', JSON.stringify(['NSUserActivityTypeBrowsingWeb']));
plutil('CFBundleDocumentTypes', '-json', JSON.stringify([{ CFBundleTypeName: 'HTML Document', CFBundleTypeRole: 'Viewer', LSItemContentTypes: ['public.html', 'public.xhtml'] }]));

cutFuses(framework);

const identity = process.env.DRIFT_SIGN_IDENTITY || '';
// Passkeys with Touch ID (src/main/passkeys.js) need a keychain access group in the
// app's entitlements, which macOS accepts only with a provisioning profile of the same
// team: DRIFT_TEAM_ID and DRIFT_PROVISION_PROFILE (a .provisionprofile file).
// Without them, security keys still work; Touch ID passkeys are simply not offered.
const team = process.env.DRIFT_TEAM_ID || '';
const provision = process.env.DRIFT_PROVISION_PROFILE || '';
let appEntitlements = path.join(root, 'scripts', 'entitlements.mac.plist');
if (identity && team && provision) {
  const group = `${team}.${BUNDLE_ID}.webauthn`;
  fs.copyFileSync(provision, path.join(contents, 'embedded.provisionprofile'));
  fs.writeFileSync(path.join(resources, 'webauthn.json'), JSON.stringify({ keychainAccessGroup: group }));
  appEntitlements = path.join(out, 'entitlements.app.plist');
  fs.copyFileSync(path.join(root, 'scripts', 'entitlements.mac.plist'), appEntitlements);
  run('plutil', ['-insert', 'keychain-access-groups', '-json', JSON.stringify([group]), appEntitlements]);
  run('plutil', ['-insert', 'com.apple.application-identifier', '-string', `${team}.${BUNDLE_ID}`, appEntitlements]);
  run('plutil', ['-insert', 'com.apple.developer.team-identifier', '-string', team, appEntitlements]);
}
function sign(target, entitlements = path.join(root, 'scripts', 'entitlements.mac.plist')) {
  const extra = identity ? ['--options', 'runtime', '--timestamp', '--entitlements', entitlements] : [];
  run('codesign', ['--force', '--sign', identity || '-', ...extra, target]);
}
// Mach-O binaries start with one of these magic numbers (64-bit, either byte order, or universal).
function isMachO(file) {
  const fd = fs.openSync(file, 'r');
  const b = Buffer.alloc(4);
  const n = fs.readSync(fd, b, 0, 4, 0);
  fs.closeSync(fd);
  return n === 4 && ['cffaedfe', 'feedfacf', 'cafebabe'].includes(b.toString('hex'));
}
// Inside out: every loose binary and nested bundle before the bundle holding it,
// the app last. `codesign --deep` would miss binaries kept under Resources (Squirrel's ShipIt).
function signApp() {
  const items = [];
  (function walk(dir) {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name);
      if (e.isSymbolicLink()) continue;
      if (e.isDirectory()) { walk(p); if (/\.(app|framework)$/.test(e.name)) items.push(p); } else if (isMachO(p)) items.push(p);
    }
  })(path.join(contents, 'Frameworks'));
  for (const f of fs.readdirSync(path.join(contents, 'MacOS'))) if (f !== 'Drift') items.push(path.join(contents, 'MacOS', f));
  for (const p of items) sign(p);
  sign(appPath, appEntitlements);
  run('codesign', ['--verify', '--deep', '--strict', appPath]);
}

console.log(identity ? `Signing with ${identity}…` : 'Signing locally…');
run('xattr', ['-cr', appPath]);
// Engine with Widevine: VMP signing (castLabs EVS account) comes after every
// change to the app and before code signing. Without it, test streams play but
// commercial services refuse.
if (dev.drm && process.env.ORBE_EVS) {
  console.log('VMP signing (EVS)…');
  run('python3', ['-m', 'castlabs_evs.vmp', 'sign-pkg', out]);
}
signApp();
checkFuses(framework);
console.log('App ready: ' + appPath);

// The zip is what Drift's updater downloads (src/main/updates.js); the DMG is for people.
if (args.includes('--dmg')) {
  const name = `Drift-${pkg.version}-mac-${process.arch}`;
  const zip = path.join(out, name + '.zip');
  const dmg = path.join(out, name + '.dmg');
  fs.rmSync(zip, { force: true });
  run('ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', appPath, zip]);
  console.log('Zip: ' + zip);

  // shortcut: plain Finder window (app + Applications link), no background art; a styled window needs a .DS_Store made by Finder.
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-dmg-'));
  run('ditto', [appPath, path.join(stage, 'Drift.app')]);
  fs.symlinkSync('/Applications', path.join(stage, 'Applications'));
  // The mounted disk shows Drift's icon: .VolumeIcon.icns, plus the "has custom icon" Finder flag
  // (0x0400) on the volume's root, set on a writable copy that is then compressed.
  fs.copyFileSync(path.join(root, 'assets', 'drift.icns'), path.join(stage, '.VolumeIcon.icns'));
  const rw = path.join(out, name + '-rw.dmg');
  run('hdiutil', ['create', '-volname', 'Drift', '-srcfolder', stage, '-fs', 'HFS+', '-format', 'UDRW', '-ov', rw]);
  fs.rmSync(stage, { recursive: true, force: true });
  const mount = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-vol-'));
  run('hdiutil', ['attach', rw, '-nobrowse', '-noautoopen', '-mountpoint', mount]);
  try {
    run('xattr', ['-wx', 'com.apple.FinderInfo', '0000000000000000040000000000000000000000000000000000000000000000', mount]);
  } finally {
    try { run('hdiutil', ['detach', mount]); } catch { run('hdiutil', ['detach', '-force', mount]); }
  }
  fs.rmSync(dmg, { force: true });
  run('hdiutil', ['convert', rw, '-format', 'ULFO', '-o', dmg]);
  fs.rmSync(rw, { force: true });
  if (identity) run('codesign', ['--force', '--sign', identity, '--timestamp', dmg]);
  const profile = process.env.DRIFT_NOTARY_PROFILE;
  if (identity && profile) {
    console.log('Notarizing (a few minutes)…');
    run('xcrun', ['notarytool', 'submit', dmg, '--keychain-profile', profile, '--wait'], { stdio: 'inherit' });
    run('xcrun', ['stapler', 'staple', dmg]);
  }
  console.log('DMG: ' + dmg);
}

if (args.includes('--install')) {
  const dest = '/Applications/Drift.app';
  fs.rmSync(dest, { recursive: true, force: true });
  run('ditto', [appPath, dest]);
  console.log('Installed in ' + dest);
}
