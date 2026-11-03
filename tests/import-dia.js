// Import de la barre latérale de Dia (src/main/import-dia.js). Une base « à la Dia » est fabriquée
// ici : SQLite avec 80 octets réservés par page, une partie des données seulement dans son
// journal (-wal), puis chiffrée page à page comme le fait SQLCipher 4 avec la clé dérivée.
// Le trousseau n'est jamais touché : le secret est donné au module.
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/import-dia.js node scripts/dev.js --selftest
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');

module.exports = async function diaImportTests(ctx) {
  const { store } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const dia = require('../src/main/import-dia');
  const arc = require('../src/main/import-arc');
  const { DatabaseSync } = require('node:sqlite');
  const { PAGE, RESERVE } = dia;

  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-dia-'));
  const dir = path.join(root, 'Default');
  fs.mkdirSync(dir);
  const plainFile = path.join(root, 'plain.db');
  // Base vide de 4096 octets par page, puis 80 octets réservés (octet 20 de l'en-tête).
  let db = new DatabaseSync(plainFile);
  db.exec('PRAGMA page_size = 4096; VACUUM;');
  db.close();
  const head = fs.readFileSync(plainFile);
  head[20] = RESERVE;
  head.writeUInt16BE(PAGE - RESERVE, 105); // début de la zone des cellules de la page 1 (vide) : la fin utile
  fs.writeFileSync(plainFile, head);
  db = new DatabaseSync(plainFile);
  db.exec(`CREATE TABLE spaces(id TEXT, title TEXT, creation_date TEXT, theme TEXT);
    CREATE TABLE nodes(id INTEGER PRIMARY KEY, kind TEXT, entity_id TEXT, parent_id INTEGER, "order" INTEGER, deleted_at TEXT, space_id TEXT);
    CREATE TABLE tab_groups(id TEXT, title TEXT, icon TEXT, behavior TEXT);
    CREATE TABLE tabs(id TEXT, creation_date TEXT);
    CREATE TABLE content_panes(id TEXT, custom_title TEXT, variant TEXT);
    CREATE TABLE web_contents(content_pane_id TEXT, url TEXT, title TEXT);
    INSERT INTO spaces VALUES ('s1', 'Travail', '2026-10-01 08:00:00.000', 'blue');`);
  const tab = (node, parent, order, space, pane, url, title, custom = '') => {
    db.exec(`INSERT INTO nodes VALUES (${node}, 'tab', 't${node}', ${parent}, ${order}, NULL, '${space}');
      INSERT INTO nodes VALUES (${node * 10}, 'content_pane', '${pane}', ${node}, 0, NULL, '${space}');
      INSERT INTO content_panes VALUES ('${pane}', '${custom}', 'web_content');
      INSERT INTO web_contents VALUES ('${pane}', '${url}', '${title}');`);
  };
  db.exec(`INSERT INTO nodes VALUES (1, 'favorites', NULL, NULL, 0, NULL, 's1');
    INSERT INTO nodes VALUES (2, 'pinned_container', NULL, NULL, 1, NULL, 's1');
    INSERT INTO nodes VALUES (3, 'window', NULL, NULL, 2, NULL, 's1');
    INSERT INTO nodes VALUES (4, 'group', 'g1', 2, 1, NULL, 's1');
    INSERT INTO tab_groups VALUES ('g1', 'Docs', NULL, NULL);`);
  tab(5, 1, 0, 's1', 'p5', 'https://mail.exemple.fr/', 'Courrier');
  tab(6, 2, 0, 's1', 'p6', 'https://agenda.exemple.fr/', 'Agenda', 'Mon agenda');
  tab(7, 4, 0, 's1', 'p7', 'https://docs.exemple.fr/a', 'Doc A');
  tab(8, 3, 0, 's1', 'p8', 'https://news.exemple.fr/', 'Actualités');
  // Un onglet effacé : pas importé.
  db.exec("INSERT INTO nodes VALUES (9, 'tab', 't9', 3, 1, '2026-10-02 10:00:00', 's1');");
  // La suite seulement dans le journal : base en WAL, connexion gardée ouverte (pas de report).
  db.exec('PRAGMA journal_mode = WAL; PRAGMA wal_autocheckpoint = 0;');
  db.exec("INSERT INTO spaces VALUES ('s2', 'Perso', '2026-10-05 08:00:00.000', 'green');");
  db.exec(`INSERT INTO nodes VALUES (20, 'window', NULL, NULL, 0, NULL, 's2');`);
  tab(21, 20, 0, 's2', 'p21', 'https://recettes.exemple.fr/pain', 'Pain au levain');
  const mainBytes = fs.readFileSync(plainFile);
  const walBytes = fs.readFileSync(plainFile + '-wal');

  // Chiffrement à la manière de SQLCipher 4 (clé brute), avec la clé que Dia dériverait.
  const SECRET = 'secret-de-dia-pour-le-test';
  const rootKey = crypto.pbkdf2Sync(Buffer.from(SECRET), 'saltysalt', 1003, 16, 'sha1');
  const key = dia.dbKey(rootKey, 'profile/Default/tabs');
  const enc = (page, first) => {
    const iv = crypto.randomBytes(16);
    const c = crypto.createCipheriv('aes-256-cbc', key, iv);
    c.setAutoPadding(false);
    const body = Buffer.concat([c.update(page.subarray(first ? 16 : 0, PAGE - RESERVE)), c.final()]);
    return Buffer.concat([first ? crypto.randomBytes(16) : Buffer.alloc(0), body, iv, crypto.randomBytes(RESERVE - 16)]);
  };
  const out = [];
  for (let i = 0; i < mainBytes.length / PAGE; i++) out.push(enc(mainBytes.subarray(i * PAGE, (i + 1) * PAGE), i === 0));
  fs.writeFileSync(path.join(dir, 'tabs.db'), Buffer.concat(out));
  const wal = Buffer.from(walBytes);
  for (let off = 32; off + 24 + PAGE <= wal.length; off += 24 + PAGE) {
    const n = wal.readUInt32BE(off);
    enc(wal.subarray(off + 24, off + 24 + PAGE), n === 1).copy(wal, off + 24);
  }
  fs.writeFileSync(path.join(dir, 'tabs.db-wal'), wal);
  db.close();

  const saved = { root: dia.env.root, secret: dia.env.secret };
  dia.env.root = root;
  dia.env.secret = async () => SECRET;
  check('les profils de Dia : le tabs.db de « Default »', dia.available() && dia.databases().length === 1);
  check('mauvaise clé : rien n’est lu (null)', dia.decrypt(path.join(dir, 'tabs.db'), dia.dbKey(rootKey, 'profile/Autre/tabs')) === null);
  const data = await dia.read();
  const s1 = data && data.spaces.find((s) => s.name === 'Travail');
  const s2 = data && data.spaces.find((s) => s.name === 'Perso');
  check('base déchiffrée, journal compris : les deux Espaces, dont celui qui n’est que dans le -wal', !!s1 && !!s2 && data.idKey === 'diaId', JSON.stringify(data && data.spaces.map((s) => s.name)));
  check('épinglés et dossiers, nom personnalisé, onglets ouverts (sans l’onglet effacé), couleur',
    s1 && JSON.stringify(s1.pinned) === JSON.stringify([{ type: 'tab', url: 'https://agenda.exemple.fr/', title: 'Agenda', name: 'Mon agenda' }, { type: 'folder', name: 'Docs', children: [{ type: 'tab', url: 'https://docs.exemple.fr/a', title: 'Doc A', name: '' }] }])
      && s1.today.map((t) => t.url).join() === 'https://news.exemple.fr/' && s1.color === '#4A90E2' && s2.today[0].title === 'Pain au levain', JSON.stringify(s1));
  check('favoris : ceux du profil', data && data.favorites.default && data.favorites.default.map((f) => f.url).join() === 'https://mail.exemple.fr/');

  // Dans l'état d'Orbe : sur une copie, deux fois (le second import n'ajoute rien).
  const state = JSON.parse(JSON.stringify(store.state));
  const added = arc.merge(data, state);
  const again = arc.merge(data, state);
  const sp = state.spaces.find((s) => s.diaId && s.name === 'Travail');
  check('import : Espaces ajoutés, marqués « diaId » (pas « arcId »), un second import n’ajoute rien',
    added === 2 && again === 0 && !!sp && !sp.arcId && sp.pinned.length === 2 && sp.pinned[1].type === 'folder' && state.tabs[sp.pinned[0].id].customTitle === 'Mon agenda', JSON.stringify({ added, again }));

  dia.env.root = saved.root;
  dia.env.secret = saved.secret;
  fs.rmSync(root, { recursive: true, force: true });
  if (!ctx.check && failed) throw new Error(`${failed} vérification(s) en échec`);
};
