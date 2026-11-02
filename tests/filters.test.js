// Moteur de filtres EasyList / uBlock : logique pure, sans Electron.
//   node tests/filters.test.js
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { Engine } = require('../src/main/filters');

const LIST = `[Adblock Plus 2.0]
! commentaire
||pub.example^
||cdn.example/ads/*
/banner/ad-$image
-advert-728.
||track.example^$third-party
||ok.example/x.js$script,domain=journal.fr|~sport.journal.fr
@@||pub.example/allowed.js
||important.example^$important
@@||important.example^
||only1p.example^$~third-party
||nocss.example^$~stylesheet
@@||amis.fr^$document
@@||sobre.fr^$generichide
/^https?:\\/\\/regex\\./
||redirect.example^$redirect=noop.js
||foo.example^
||foo.example^$badfilter
||bar.example^$third-party
||bar.example^$third-party,badfilter
##.ad-banner
##div[id^="google_ads"]
##.has-heavy:has(.x)
journal.fr##.pave-pub
~sport.journal.fr##.generique-sauf-sport
journal.fr#@#.ad-banner
example.com##+js(nobab)
example.com##.x:has-text(Sponsored)
example.org##^script:has-text(ads)
site.*##.x
`;
const e = new Engine();
e.addList(LIST);
const req = (url, page = 'https://journal.fr/a', type = 'script', thirdParty = true) => e.match({ url, firstPartyUrl: page, type, thirdParty });

test('règles d’hôte, de chemin, avec * et ^', () => {
  assert.equal(req('https://pub.example/x.js'), 'block');
  assert.equal(req('https://a.b.pub.example/x.js'), 'block');
  assert.equal(req('https://notpub.example/x.js'), null);
  assert.equal(req('https://cdn.example/ads/1.js'), 'block');
  assert.equal(req('https://cdn.example/news/1.js'), null);
  assert.equal(req('https://site.fr/img/banner/ad-1.png', undefined, 'image'), 'block');
  assert.equal(req('https://site.fr/img/banner/ad-1.png', undefined, 'script'), null);
  assert.equal(req('https://site.fr/x-advert-728.gif', undefined, 'image'), 'block');
});

test('exceptions, important, badfilter', () => {
  assert.equal(req('https://pub.example/allowed.js'), 'allow');
  assert.equal(req('https://important.example/x'), 'block');
  assert.equal(req('https://foo.example/x'), null);
  assert.equal(req('https://bar.example/x'), null);
});

test('tiers / premier, types, domain=', () => {
  assert.equal(req('https://track.example/p', undefined, 'ping', true), 'block');
  assert.equal(req('https://track.example/p', undefined, 'ping', false), null);
  assert.equal(req('https://only1p.example/p', undefined, 'xhr', false), 'block');
  assert.equal(req('https://only1p.example/p', undefined, 'xhr', true), null);
  assert.equal(req('https://nocss.example/a.css', undefined, 'stylesheet'), null);
  assert.equal(req('https://nocss.example/a.js', undefined, 'script'), 'block');
  assert.equal(req('https://ok.example/x.js', 'https://www.journal.fr/'), 'block');
  assert.equal(req('https://ok.example/x.js', 'https://sport.journal.fr/'), null);
  assert.equal(req('https://ok.example/x.js', 'https://autre.fr/'), null);
});

test('@@…$document : rien n’est bloqué sur le site', () => {
  assert.equal(req('https://pub.example/x.js', 'https://www.amis.fr/'), 'allow');
  assert.equal(e.css('https://amis.fr/'), '');
});

test('règles écartées : expression régulière, redirect', () => {
  assert.equal(req('https://regex.example/'), null);
  assert.equal(req('https://redirect.example/x.js'), null);
});

test('masquage : génériques, par site, exceptions, exclusions', () => {
  const css = e.css('https://www.journal.fr/article');
  assert.match(css, /\.pave-pub\{display:none!important\}/);
  assert.match(css, /div\[id\^="google_ads"\]/);
  assert.match(css, /\.generique-sauf-sport/);
  assert.doesNotMatch(css, /\.ad-banner/); // journal.fr#@#.ad-banner
  assert.doesNotMatch(css, /has-heavy/); // :has() générique écarté
  const sport = e.css('https://sport.journal.fr/');
  assert.doesNotMatch(sport, /generique-sauf-sport/);
  const other = e.css('https://autre.fr/');
  assert.match(other, /\.ad-banner/);
  assert.doesNotMatch(other, /pave-pub/);
  assert.doesNotMatch(e.css('https://example.com/'), /Sponsored|nobab/);
  assert.doesNotMatch(e.css('https://sobre.fr/'), /ad-banner/); // generichide
});

test('une liste réelle de taille EasyList se charge et répond vite', () => {
  const big = new Engine();
  const lines = [];
  for (let i = 0; i < 60000; i++) lines.push(i % 3 ? `||ads${i}.example^$third-party` : `/path${i}/ad-*.js`);
  for (let i = 0; i < 20000; i++) lines.push(`##.pub-${i}`);
  let t = Date.now();
  big.addList(lines.join('\n'));
  const load = Date.now() - t;
  t = Date.now();
  for (let i = 0; i < 2000; i++) big.match({ url: `https://cdn${i}.site.fr/path${i}/ad-x.js?q=${i}`, firstPartyUrl: 'https://site.fr/', type: 'script', thirdParty: true });
  const perReq = (Date.now() - t) / 2000;
  assert.ok(load < 1500, `chargement ${load} ms`);
  assert.ok(perReq < 0.2, `${perReq} ms par requête`);
});
