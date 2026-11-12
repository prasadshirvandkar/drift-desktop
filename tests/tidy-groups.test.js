// Couleurs et décoration des groupes du jour (src/main/tidy.js), sans fenêtre :
//   node tests/tidy-groups.test.js
const assert = require('node:assert/strict');
const Module = require('module');

const orig = Module.prototype.require;
Module.prototype.require = function requireStub(id) {
  if (id === 'electron') {
    return {
      app: { getPath: () => '/tmp', isReady: () => false, on() {}, whenReady: () => Promise.resolve() },
      BrowserWindow: class {},
      ipcMain: { handle() {}, on() {} },
      nativeTheme: { shouldUseDarkColors: false },
    };
  }
  return orig.apply(this, arguments);
};

const tidy = require('../src/main/tidy');

const a = tidy.groupTone('Swift', { hosts: ['127.0.0.1'] });
const b = tidy.groupTone('Swift', { hosts: ['127.0.0.1', '127.0.0.1'] });
assert.equal(a.css, b.css, 'same name → stable color');
assert.match(a.css, /^#[0-9a-f]{6}$/i);
assert.match(a.h, /^#[0-9a-f]{6}$/i);
assert.match(a.t, /^#[0-9a-f]{6}$/i);

const github = tidy.groupTone('Code', { hosts: ['github.com', 'github.com'] });
const byName = tidy.groupTone('Code', { hosts: [] });
assert.equal(github.css, tidy.GROUP_PALETTE[tidy.HOST_TONE['github.com']].c);
assert.notEqual(github.css, byName.css, 'site-derived tone beats name hash when known');

const themed = tidy.groupTone('Docs', { hosts: ['unknown.example'], themes: ['#2563eb'] });
const pastel = tidy.pastelize('#2563eb');
assert.equal(themed.css, pastel.c);
assert.notEqual(pastel.h, pastel.t);

const rows = [
  { id: '1', group: 'Swift', url: 'http://a.example/' },
  { id: '2', group: 'Swift', url: 'http://a.example/' },
  { id: '3', group: 'Travel', url: 'http://b.example/' },
  { id: '4', group: 'Travel', url: 'http://b.example/' },
  { id: '5', url: 'http://c.example/' },
];
tidy.decorateGroups(rows, ['Swift']);
assert.equal(rows.filter((r) => r.groupStart).map((r) => r.groupStart).join(), 'Swift,Travel');
assert.equal(rows.filter((r) => r.groupEnd).length, 2);
assert.equal(rows[0].groupOpen, false);
assert.equal(rows[1].groupOpen, false);
assert.equal(rows[2].groupOpen, true);
assert.equal(rows[4].inGroup, undefined);
assert.match(rows[0].groupColor, /^#[0-9a-f]{6}$/i);
assert.equal(rows[0].groupColor, rows[1].groupColor);
assert.notEqual(rows[0].groupColor, rows[2].groupColor);

const lone = [{ id: 'x', group: 'Alone', url: 'http://x/' }];
tidy.decorateGroups(lone, []);
assert.equal(lone[0].groupStart, undefined, 'singleton runs stay unlabeled');

console.log('tidy-groups: ok');
