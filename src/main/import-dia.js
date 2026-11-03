// Import de la barre latérale de Dia (1.55 et suivants) : Espaces, épinglés et dossiers,
// onglets ouverts, favoris. Dia les garde dans User Data/<profil>/tabs.db, une base SQLCipher 4
// (pages de 4096 octets, 80 octets réservés : vecteur AES puis HMAC-SHA512, clé brute de 32
// octets). La clé vient du secret « Dia Safe Storage » du trousseau, comme pour Chromium
// (PBKDF2-SHA1, « saltysalt », 1003 tours, 16 octets), puis :
//   HKDF-SHA256(ikm: clé Chromium, sel: HMAC-SHA256(SEL_DIA, étiquette), info: étiquette, 32)
// avec l'étiquette « profile/<dossier du profil>/tabs ». Relevé par Cra
// (github.com/VictorKildahl/cra, docs/arc-reverse-engineering.md, DiaSidebar.swift, MIT).
// La base est déchiffrée en mémoire, avec les trames validées de son journal (-wal : Dia la
// garde ouverte, les derniers changements n'y sont souvent que là), écrite le temps de la
// lecture dans un fichier lisible par l'utilisateur seul, lue par node:sqlite, puis effacée.
// Le résultat a la forme de celle d'import-arc.js `read`, et passe par son `merge`.
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { execFile } = require('child_process');
const { store } = require('./store');

const PAGE = 4096;
const RESERVE = 80;
const SALT_KEY = Buffer.from('iOe1Ue/XtonbieE/5m1nAgewvWQlePHRcKnoU10EyOM=', 'base64');
const THEMES = { red: '#F25C54', orange: '#F5913E', yellow: '#F8D558', green: '#5DBB63', blue: '#4A90E2', pink: '#F27BAA', purple: '#9B6FE0' };

const env = {
  root: process.platform === 'darwin' ? path.join(os.homedir(), 'Library', 'Application Support', 'Dia', 'User Data') : '',
  security: '/usr/bin/security',
  secret: null, // pour les tests : () => secret
};

const available = () => !!env.root && databases().length > 0;

// Les tabs.db des profils, dans l'ordre des dossiers.
function databases() {
  let names = [];
  try { names = fs.readdirSync(env.root); } catch { return []; }
  return names.filter((n) => n === 'Default' || n.startsWith('Profile ')).sort()
    .map((profile) => ({ profile, file: path.join(env.root, profile, 'tabs.db') }))
    .filter((d) => fs.existsSync(d.file));
}

// Clé Chromium (16 octets) depuis le secret du trousseau ; null si refusé ou absent.
async function rootKey() {
  let secret = '';
  try {
    if (env.secret) secret = await env.secret();
    else {
      secret = await new Promise((resolve, reject) => execFile(env.security, ['find-generic-password', '-w', '-s', 'Dia Safe Storage'], { timeout: 60e3, encoding: 'utf8' }, (err, out) => (err ? reject(err) : resolve(out))));
      secret = secret.replace(/\r?\n$/, '');
    }
  } catch { return null; }
  return secret ? crypto.pbkdf2Sync(Buffer.from(secret, 'utf8'), 'saltysalt', 1003, 16, 'sha1') : null;
}

function dbKey(root, label) {
  const info = Buffer.from(label, 'utf8');
  const salt = crypto.createHmac('sha256', SALT_KEY).update(info).digest();
  return Buffer.from(crypto.hkdfSync('sha256', root, salt, info, 32));
}

function decryptPage(page, first, key) {
  const start = first ? 16 : 0; // la page 1 commence par le sel de SQLCipher, pas par l'en-tête SQLite
  const iv = page.subarray(PAGE - RESERVE, PAGE - RESERVE + 16);
  const d = crypto.createDecipheriv('aes-256-cbc', key, iv);
  d.setAutoPadding(false);
  const plain = Buffer.concat([d.update(page.subarray(start, PAGE - RESERVE)), d.final()]);
  return Buffer.concat([first ? Buffer.from('SQLite format 3\0', 'latin1') : Buffer.alloc(0), plain, Buffer.alloc(RESERVE)]);
}

// La base en SQLite ordinaire (Buffer), journal compris ; null pour une mauvaise clé.
function decrypt(file, key) {
  let data;
  try { data = fs.readFileSync(file); } catch { return null; }
  if (data.length < PAGE || data.length % PAGE) return null;
  const pages = new Map();
  let count = data.length / PAGE;
  for (let i = 0; i < count; i++) pages.set(i + 1, data.subarray(i * PAGE, (i + 1) * PAGE));
  let wal = null;
  try { wal = fs.readFileSync(file + '-wal'); } catch {}
  if (wal && wal.length > 32 && wal.readUInt32BE(8) === PAGE) {
    // Trames d'une génération antérieure du journal : un autre sel. Après la dernière
    // validation : une transaction inachevée.
    const salt = wal.subarray(16, 24);
    let pending = new Map();
    for (let off = 32; off + 24 + PAGE <= wal.length && wal.subarray(off + 8, off + 16).equals(salt); off += 24 + PAGE) {
      pending.set(wal.readUInt32BE(off), wal.subarray(off + 24, off + 24 + PAGE));
      const commit = wal.readUInt32BE(off + 4);
      if (commit > 0) { for (const [n, p] of pending) pages.set(n, p); pending = new Map(); count = commit; }
    }
  }
  if (count < 1 || count > pages.size) return null;
  const out = [];
  try { for (let n = 1; n <= count; n++) { if (!pages.has(n)) return null; out.push(decryptPage(pages.get(n), n === 1, key)); } } catch { return null; }
  const plain = Buffer.concat(out);
  // La bonne clé fait de la page 1 un en-tête SQLite : pages de 4096 octets, fractions 64/32/32.
  if (plain[16] !== 0x10 || plain[17] !== 0 || plain[21] !== 64 || plain[22] !== 32 || plain[23] !== 32) return null;
  return plain;
}

// Lecture de la base claire : Espaces, avec épinglés (dossiers compris), onglets ouverts, favoris.
function readPlain(buf) {
  const { DatabaseSync } = require('node:sqlite');
  const tmp = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'drift-dia-')), 'tabs.db');
  fs.writeFileSync(tmp, buf, { mode: 0o600 });
  const db = new DatabaseSync(tmp, { readOnly: true });
  try {
    const rows = (sql) => db.prepare(sql).all();
    const byId = (sql) => new Map(rows(sql).map((r) => [String(r.id), r]));
    const nodes = rows('SELECT id, kind, entity_id, parent_id, space_id FROM nodes WHERE deleted_at IS NULL ORDER BY "order"');
    const children = new Map();
    for (const n of nodes) if (n.parent_id != null) { if (!children.has(n.parent_id)) children.set(n.parent_id, []); children.get(n.parent_id).push(n); }
    const groups = byId('SELECT id, title FROM tab_groups');
    const panes = byId('SELECT p.id, p.custom_title, w.url, w.title FROM content_panes p JOIN web_contents w ON w.content_pane_id = p.id');
    const items = (node) => {
      const kids = children.get(node.id) || [];
      if (node.kind === 'tab') return kids.flatMap(items); // une vue scindée : ses onglets côte à côte
      if (node.kind === 'content_pane') {
        const p = panes.get(String(node.entity_id));
        if (!p || !/^https?:/i.test(p.url || '')) return [];
        return [{ type: 'tab', url: p.url, title: p.title || '', name: p.custom_title || '' }];
      }
      if (node.kind === 'group') {
        const g = groups.get(String(node.entity_id));
        return [{ type: 'folder', name: (g && g.title) || store.t('tabs.folderDefault'), children: kids.flatMap(items) }];
      }
      return [];
    };
    const contents = (kind, space) => nodes.filter((n) => n.kind === kind && n.space_id === space).flatMap((c) => (children.get(c.id) || []).flatMap(items));
    const flat = (list) => list.flatMap((n) => (n.type === 'folder' ? flat(n.children) : [n]));
    return rows('SELECT id, title, theme FROM spaces ORDER BY creation_date').map((s) => ({
      diaId: String(s.id),
      name: s.title || store.t('spaces.defaultName'),
      color: THEMES[s.theme] || '',
      favorites: flat(contents('favorites', s.id)),
      pinned: contents('pinned_container', s.id),
      today: flat(contents('window', s.id)),
    }));
  } finally {
    db.close();
    fs.rmSync(path.dirname(tmp), { recursive: true, force: true });
  }
}

// Tous les profils de Dia → { spaces, favorites, profiles, idKey } pour import-arc.js `merge`.
// Rend null sans clé (trousseau refusé), { spaces: [] } si rien ne se lit.
async function read() {
  const root = await rootKey();
  if (!root) return null;
  const spaces = [];
  const favorites = {};
  const profiles = [];
  for (const { profile, file } of databases()) {
    const plain = decrypt(file, dbKey(root, `profile/${profile}/tabs`));
    if (!plain) continue;
    const key = profile === 'Default' ? 'default' : 'dia:' + profile;
    let found;
    try { found = readPlain(plain); } catch (err) { console.error('[orbe] import Dia', profile, err.message); continue; }
    if (!found.length) continue;
    profiles.push(key);
    const favs = favorites[key] || (favorites[key] = []);
    for (const sp of found) {
      for (const f of sp.favorites) if (!favs.some((x) => x.url === f.url)) favs.push(f);
      spaces.push({ arcId: `${profile}:${sp.diaId}`, name: sp.name, icon: '', color: sp.color, profile: key, pinned: sp.pinned, today: sp.today });
    }
  }
  for (const k of Object.keys(favorites)) if (!favorites[k].length) delete favorites[k];
  return { spaces, favorites, profiles, idKey: 'diaId' };
}

module.exports = { env, available, databases, rootKey, dbKey, decrypt, readPlain, read, PAGE, RESERVE };
