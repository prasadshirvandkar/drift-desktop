// Sensations : barre translucide lisible, accueil (vague du logo, musique,
// démonstrations des premiers gestes), « Réduire les animations ».
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const PROPS = `(a) => [...new Set(a.effect.getKeyframes().flatMap((k) => Object.keys(k)))].filter((k) => !['offset', 'easing', 'composite', 'computedOffset'].includes(k)).sort()`;
const HOSTILE = '<img src=x onerror="window.pwned=1"><b>gras</b>.txt';

module.exports = {
  nom: 'Sensations',
  async test(ctx, t) {
    const { shell, jusqua, sleep } = ctx;
    const reduit = await shell.evaluate(() => matchMedia('(prefers-reduced-motion: reduce)').matches);
    const animer = (titre, fn) => (reduit ? t.ignorer(titre, '« Réduire les animations » est actif') : t.avecEcran('verifier', titre, fn));
    const cdp = await shell.context().newCDPSession(shell);
    await cdp.send('Performance.enable');
    const compteurs = async () => Object.fromEntries((await cdp.send('Performance.getMetrics')).metrics.map((x) => [x.name, x.value]));
    const mesurer = async (ms) => {
      await shell.evaluate(() => { const p = (window.__img = { t: [], on: true }); const f = () => { p.t.push(performance.now()); if (p.on) requestAnimationFrame(f); }; requestAnimationFrame(f); });
      const avant = await compteurs();
      await sleep(ms);
      const apres = await compteurs();
      const t0 = await shell.evaluate(() => { window.__img.on = false; return window.__img.t; });
      const ecarts = t0.slice(1).map((x, i) => x - t0[i]).sort((a, b) => a - b);
      return { misesEnPage: apres.LayoutCount - avant.LayoutCount, images: ecarts.length, mediane: Math.round(ecarts[Math.floor(ecarts.length / 2)] * 10) / 10, p95: Math.round(ecarts[Math.floor(ecarts.length * 0.95)] * 10) / 10 };
    };

    await ctx.ouvrir('/a', 'Page A');

    // --- Barre translucide : texte lisible sur le fond tel qu'il s'affiche -----------------
    await t.verifier('barre translucide, thème gris moyen : titres et texte discret gardent 4,5 de contraste sur le fond affiché, quel que soit l’arrière-plan', async () => {
      const Theme = require('../../src/renderer/theme');
      const avant = await ctx.principal(({ w, store }) => { const sp = w.space; const a = { translucent: store.state.settings.translucent, theme: { colors: [sp.color, sp.color2, sp.color3].filter(Boolean), intensity: sp.intensity, mode: sp.mode || 'auto' } }; store.state.settings.translucent = true; w.setTheme({ colors: ['#8a8f98'], intensity: 0.9, grain: 0, texture: 'grain', mode: 'light' }); return a; });
      try {
        const sombre = await ctx.principal(({ electron }) => electron.nativeTheme.shouldUseDarkColors);
        const vu = await jusqua(() => shell.evaluate(() => {
          const cs = getComputedStyle(document.body);
          if (!document.body.classList.contains('translucent') || !/0\.8\)$/.test(cs.getPropertyValue('--paint').trim())) return null;
          const nombres = (c) => c.match(/[\d.]+/g).map(Number);
          const titre = document.querySelector('#today .row.tab .title');
          const discret = document.getElementById('space-name');
          return { fond: nombres(cs.getPropertyValue('--paint')), titre: nombres(getComputedStyle(titre).color), discret: nombres(getComputedStyle(discret).color) };
        }), 'barre translucide peinte');
        assert.equal(vu.fond[3], 0.8, 'fond peint à 80 % d’opacité');
        for (const derriere of Theme.BACKDROP[sombre ? 'dark' : 'light']) {
          const fond = Theme.over(vu.fond.slice(0, 3), 0.8, derriere);
          for (const [nom, c] of [['titre', vu.titre], ['texte discret', vu.discret]]) {
            const texte = Theme.over(c.slice(0, 3), c.length > 3 ? c[3] : 1, fond);
            const k = Theme.contrast(texte, fond);
            assert.ok(k >= 4.5, `${nom} sur un arrière-plan ${derriere.join(',')} : contraste ${k.toFixed(2)}`);
          }
        }
      } finally {
        await ctx.principal(({ w, store, win }, a) => { store.state.settings.translucent = a.translucent; w.setTheme(a.theme); win.OrbeWindow.pushAll(); }, avant);
      }
    });

    // --- Accueil : la vague du logo, le bouton de la musique --------------------------------
    await ctx.principal(({ w }) => { w.openInternal('welcome.html'); });
    const accueil = await ctx.attendrePage('welcome.html');
    accueil.setDefaultTimeout(6000);
    await jusqua(() => accueil.evaluate(() => typeof music === 'object' && music.asked === true), 'accueil chargé');
    const mouvements = () => accueil.evaluate(`(() => { const de = (sel) => [...document.querySelectorAll(sel)].flatMap((el) => el.getAnimations().map((a) => ({ nom: a.animationName, props: (${PROPS})(a), duree: a.effect.getTiming().duration, retard: a.effect.getTiming().delay }))); return { vagues: de('.orb .wave'), anneau: de('.orb .mark i'), halo: de('.orb .halo').map((x) => x.nom).sort() }; })()`);

    await animer('accueil : trois anneaux partent du logo l’un après l’autre, l’anneau blanc s’enroule puis respire, le halo de couleurs tourne — transformations et opacité seulement', async () => {
      await accueil.reload();
      await jusqua(() => accueil.evaluate(() => typeof music === 'object' && document.querySelectorAll('.orb .wave').length === 3), 'accueil rechargé');
      const m = await mouvements();
      assert.deepEqual(m.vagues, [260, 520, 780].map((retard) => ({ nom: 'wave', props: ['opacity', 'transform'], duree: 1800, retard })));
      assert.deepEqual(m.anneau.map((x) => x.nom).sort(), ['ring-breathe', 'ring-in']);
      assert.ok(m.anneau.every((x) => x.props.every((p) => p === 'opacity' || p === 'transform')), JSON.stringify(m.anneau));
      assert.deepEqual(m.halo, ['halo-in', 'turn']);
      const cdpA = await accueil.context().newCDPSession(accueil);
      await cdpA.send('Performance.enable');
      const lire = async () => Object.fromEntries((await cdpA.send('Performance.getMetrics')).metrics.map((x) => [x.name, x.value]));
      await accueil.evaluate(() => { const p = (window.__img = { t: [], on: true }); const f = () => { p.t.push(performance.now()); if (p.on) requestAnimationFrame(f); }; requestAnimationFrame(f); });
      const avant = await lire();
      await sleep(1200);
      const apres = await lire();
      const t0 = await accueil.evaluate(() => { window.__img.on = false; return window.__img.t; });
      const ecarts = t0.slice(1).map((x, i) => x - t0[i]).sort((x, y) => x - y);
      const mediane = Math.round(ecarts[Math.floor(ecarts.length / 2)] * 10) / 10;
      const p95 = Math.round(ecarts[Math.floor(ecarts.length * 0.95)] * 10) / 10;
      console.log(`    accueil (vague, anneau, halo) : ${ecarts.length} images, médiane ${mediane} ms, 95e centile ${p95} ms, ${apres.LayoutCount - avant.LayoutCount} mise(s) en page`);
      // La page vient d'être rechargée : elle se dessine encore (couleurs, navigateurs trouvés)
      // pendant que la vague part. Ce qui est vérifié : aucune mise en page par image.
      assert.ok(apres.LayoutCount - avant.LayoutCount <= 4, 'mises en page pendant ' + ecarts.length + ' images : ' + (apres.LayoutCount - avant.LayoutCount));
      assert.ok(mediane < 34, 'cadence médiane : ' + mediane);
    });

    await t.verifier('accueil : le bouton de la musique se voit, un vrai clic la coupe, un second la remet', async () => {
      const bouton = accueil.locator('#music');
      assert.equal(await bouton.isVisible(), true);
      if (process.env.ORBE_UI_SHOTS) { await sleep(1500); await ctx.capture('accueil', accueil); }
      assert.equal(await bouton.getAttribute('aria-pressed'), 'true');
      await bouton.click();
      assert.equal(await bouton.getAttribute('aria-pressed'), 'false');
      assert.equal(await accueil.evaluate(() => getComputedStyle(document.querySelector('#music .off')).display !== 'none' && getComputedStyle(document.querySelector('#music .on')).display === 'none'), true, 'haut-parleur barré');
      assert.equal(await accueil.evaluate(() => music.audio.paused), true);
      await bouton.click();
      assert.equal(await bouton.getAttribute('aria-pressed'), 'true');
    });

    await t.verifier('accueil, « Réduire les animations » : ni vague ni anneau en mouvement', async () => {
      await accueil.emulateMedia({ reducedMotion: 'reduce' });
      try {
        const m = await accueil.evaluate(() => ({ vagues: [...document.querySelectorAll('.orb .wave')].filter((el) => getComputedStyle(el).display !== 'none').length, anneau: getComputedStyle(document.querySelector('.orb .mark i')).animationName, halo: getComputedStyle(document.querySelector('.orb .halo')).animationName }));
        assert.deepEqual(m, { vagues: 0, anneau: 'none', halo: 'none' });
      } finally { await accueil.emulateMedia({ reducedMotion: null }); }
    });

    // --- Accueil : démonstrations animées des premiers gestes --------------------------------
    await accueil.locator('#skip').click();
    await jusqua(() => accueil.evaluate(() => document.querySelector('.step.on').dataset.step === 'ready'), 'dernière étape');
    await t.verifier('accueil, premiers gestes : chacune des cinq astuces a sa petite démonstration dessinée (aucune vidéo, aucune image)', async () => {
      if (process.env.ORBE_UI_SHOTS) { await sleep(2600); await ctx.capture('accueil-gestes', accueil); }
      const vu = await accueil.evaluate(() => ({ demos: [...document.querySelectorAll('.tips .line')].map((l) => { const d = l.querySelector('.demo'); return d ? d.className.replace('demo ', '') + ':' + Math.round(d.getBoundingClientRect().width) + 'x' + Math.round(d.getBoundingClientRect().height) : ''; }), medias: document.querySelectorAll('video, img, canvas').length, large: document.documentElement.scrollWidth <= innerWidth, textes: [...document.querySelectorAll('.tips .line .grow')].every((e) => e.textContent.length > 3 && e.getBoundingClientRect().width > 60) }));
      assert.deepEqual(vu.demos, ['d-tab:64x42', 'd-pin:64x42', 'd-space:64x42', 'd-split:64x42', 'd-side:64x42']);
      assert.equal(vu.medias, 0);
      assert.ok(vu.large && vu.textes, 'les astuces gardent leur texte et tiennent dans la page');
    });

    await animer('démonstrations : des boucles de 4,2 s en transformations et opacité seulement, cadence tenue, sans mise en page', async () => {
      const m = await accueil.evaluate(`[...document.querySelectorAll('.tips .demo')].map((d) => { const as = d.getAnimations({ subtree: true }); return { n: as.length, props: [...new Set(as.flatMap(${PROPS}))].sort().join(), durees: [...new Set(as.map((a) => a.effect.getTiming().duration))].join(), sansFin: as.every((a) => a.effect.getTiming().iterations === Infinity) }; })`);
      for (const d of m) {
        assert.ok(d.n >= 1, 'au moins un mouvement par démonstration');
        assert.ok(d.props.split(',').every((p) => p === 'opacity' || p === 'transform'), d.props);
        assert.equal(d.durees, '4200');
        assert.ok(d.sansFin);
      }
      const cdpA = await accueil.context().newCDPSession(accueil);
      await cdpA.send('Performance.enable');
      const lire = async () => Object.fromEntries((await cdpA.send('Performance.getMetrics')).metrics.map((x) => [x.name, x.value]));
      await accueil.mouse.move(5, 5);
      // L'arrivée sur l'étape redessine la page (couleurs, navigateur par défaut, réponse du
      // processus principal) : la mesure commence une fois ces mises en page passées, pour ne
      // compter que celles que causeraient les boucles elles-mêmes.
      let vu = (await lire()).LayoutCount;
      await jusqua(async () => { await sleep(400); const n = (await lire()).LayoutCount; const calme = n === vu; vu = n; return calme; }, 'page de l’accueil au repos', 10000);
      await accueil.evaluate(() => { const p = (window.__img = { t: [], on: true }); const f = () => { p.t.push(performance.now()); if (p.on) requestAnimationFrame(f); }; requestAnimationFrame(f); });
      const avant = await lire();
      await sleep(2000);
      const apres = await lire();
      const t0 = await accueil.evaluate(() => { window.__img.on = false; return window.__img.t; });
      const ecarts = t0.slice(1).map((x, i) => x - t0[i]).sort((x, y) => x - y);
      const mediane = Math.round(ecarts[Math.floor(ecarts.length / 2)] * 10) / 10;
      const p95 = Math.round(ecarts[Math.floor(ecarts.length * 0.95)] * 10) / 10;
      console.log(`    démonstrations de l’accueil (cinq boucles) : ${ecarts.length} images, médiane ${mediane} ms, 95e centile ${p95} ms, ${apres.LayoutCount - avant.LayoutCount} mise(s) en page`);
      assert.ok(apres.LayoutCount - avant.LayoutCount <= 1, 'mises en page : ' + (apres.LayoutCount - avant.LayoutCount));
      assert.ok(mediane < 34, 'cadence médiane : ' + mediane);
    });

    await t.verifier('démonstrations, « Réduire les animations » : images fixes', async () => {
      await accueil.emulateMedia({ reducedMotion: 'reduce' });
      try {
        assert.equal(await accueil.evaluate(() => [...document.querySelectorAll('.tips .demo b')].filter((b) => getComputedStyle(b).animationName !== 'none').length), 0);
      } finally { await accueil.emulateMedia({ reducedMotion: null }); }
    });
  },
};
