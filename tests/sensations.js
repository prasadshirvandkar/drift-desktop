// Sensations : contraste de la barre translucide, accueil, changement d'onglet…
// Appelé par tests/selftest.js, ou seul :
//   ORBE_SCENARIO=tests/sensations.js node scripts/dev.js --selftest
// Rien n'est réellement glissé ni ouvert : ces gestes du système sont remplacés par des témoins.
const fs = require('fs');
const os = require('os');
const path = require('path');
const outils = require('./outils');

const { sleep } = outils;
const until = (fn, label, timeout = 10000) => outils.until(fn, label, timeout);

module.exports = async function sensationsTests(ctx) {
  const { first: w, store } = ctx;
  let failed = 0;
  const check = ctx.check || ((name, ok, detail = '') => { if (!ok) failed += 1; console.log(`${ok ? '  ✓' : '  ✗'} ${name}${ok || !detail ? '' : ' — ' + detail}`); });
  const ui = (js) => w.ui.webContents.executeJavaScript(js);
  const T = (k, v) => store.t(k, null, v);
  await until(() => ui('typeof S === "object" && S !== null'), 'coque chargée');

  // === Barre translucide : contraste sur le fond tel qu'il s'affiche (THM-13) ===============
  {
    const Theme = require('../src/renderer/theme');
    const SHOW = 0.2; // la barre translucide est peinte à 80 % d'opacité
    let seed = 20261010;
    const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
    const alphaOf = (c) => Number(c.match(/, ([\d.]+)\)$/)[1]);
    // Recalcul indépendant : le texte principal et le texte discret, sur le fond nu et sur le
    // voile de survol, pour chaque arrêt mêlé aux deux extrêmes de ce qui peut être derrière.
    const seenWorst = (p, dark) => {
      const ink = p.family === 'dark' ? [255, 255, 255] : [0, 0, 0];
      const fg = Theme.rgb(p.fg);
      let min = Infinity;
      for (const stop of p.stops.map(Theme.rgb)) {
        for (const back of Theme.BACKDROP[dark ? 'dark' : 'light']) {
          const bg = Theme.over(back, SHOW, stop).map(Math.round);
          for (const surface of [bg, Theme.over(ink, alphaOf(p.hover), bg)]) {
            min = Math.min(min, Theme.contrast(fg, surface), Theme.contrast(Theme.over(ink, alphaOf(p.dim), surface), surface));
          }
        }
      }
      return min;
    };
    let worst = Infinity;
    let worstOf = '';
    let before = Infinity;
    let failing = 0;
    const N = 3000;
    for (let i = 0; i < N; i++) {
      const colors = Array.from({ length: 1 + Math.floor(rnd() * 3) }, () => Theme.hex([rnd() * 255, rnd() * 255, rnd() * 255]));
      const theme = { colors, accent: colors[0], intensity: rnd(), grain: 0, texture: 'grain', mode: Theme.MODES[i % 3] };
      const dark = i % 2 === 0;
      const opaque = seenWorst(Theme.palette(theme, dark), dark);
      if (opaque < 4.5) failing += 1;
      before = Math.min(before, opaque);
      const c = seenWorst(Theme.palette(theme, dark, SHOW), dark);
      if (c < worst) { worst = c; worstOf = JSON.stringify([colors, theme.intensity, theme.mode, dark]); }
    }
    console.log(`  – barre translucide, ${N} thèmes au hasard : contraste le plus faible ${worst.toFixed(2)} (calculé pour un fond opaque : ${before.toFixed(2)}, ${failing} thème(s) sous 4,5)`);
    check('barre translucide : texte lisible (4,5 au moins) sur le fond tel qu’il s’affiche, du plus sombre au plus clair de ce qui peut être derrière — 3 000 thèmes au hasard',
      worst >= 4.5 && failing > 0, `${worst.toFixed(3)} pour ${worstOf} ; avant : ${failing} en défaut`);
    // (En clair, le pastel du premier Espace est un peu éclairci quand la barre est translucide.)
    const base = { color: Theme.FIRST[0], color2: Theme.FIRST[1] };
    check('barre translucide : le thème du premier Espace garde son fond sombre ; fond opaque : palette inchangée',
      Theme.palette(base, true, SHOW).stops.join() === Theme.palette(base, true).stops.join()
      && JSON.stringify(Theme.palette(base, true, 0)) === JSON.stringify(Theme.palette(base, true)) && JSON.stringify(Theme.palette(base, false, 0)) === JSON.stringify(Theme.palette(base, false)));
    // La barre latérale applique bien ce calcul selon le réglage.
    const dark = require('electron').nativeTheme.shouldUseDarkColors;
    const translucent0 = store.state.settings.translucent;
    const theme0 = { colors: [w.space.color, w.space.color2, w.space.color3].filter(Boolean), intensity: w.space.intensity, mode: w.space.mode, plain: w.space.plain };
    w.setTheme({ colors: ['#8a8f98'], intensity: 0.9, mode: 'light' });
    const read = () => ui('({ dim: getComputedStyle(document.body).getPropertyValue("--dim").trim(), bg: getComputedStyle(document.body).getPropertyValue("--bg").trim(), paint: getComputedStyle(document.body).getPropertyValue("--paint").trim() })');
    store.state.settings.translucent = true;
    ctx.OrbeWindow.pushAll();
    const through = Theme.palette(w.space, dark, SHOW);
    await until(async () => { const r = await read(); return r.bg === through.stops[0] && r.dim === through.dim && /0\.8\)$/.test(r.paint); }, 'palette de la barre translucide');
    store.state.settings.translucent = false;
    ctx.OrbeWindow.pushAll();
    const opaque = Theme.palette(w.space, dark);
    await until(async () => { const r = await read(); return r.bg === opaque.stops[0] && r.dim === opaque.dim && r.paint === opaque.stops[0]; }, 'palette de la barre opaque');
    check('la barre latérale prend la palette calculée pour son fond : translucide (80 %) ou opaque, selon le réglage', true);
    check('thème gris moyen : translucide, il est éloigné du texte plus que le même thème opaque', through.contrast >= 4.5 && (through.stops[0] !== opaque.stops[0] || through.dim !== opaque.dim), JSON.stringify([through.stops, through.dim, opaque.stops, opaque.dim]));
    store.state.settings.translucent = translucent0;
    w.setTheme(theme0.plain ? { colors: [] } : theme0);
    if (theme0.plain) w.setTheme({ intensity: theme0.intensity, mode: theme0.mode });
    ctx.OrbeWindow.pushAll();
  }

  // === Accueil : musique et vague du logo (SON-3, IMP-2, ANI-28) ============================
  {
    const { win } = ctx;
    const gen = require('../scripts/make-sounds');
    const sounds = require('../src/main/sounds');
    const file = path.join(__dirname, '..', 'src', 'renderer', 'musique', 'welcome.wav');
    const buf = fs.readFileSync(file);
    const { samples, rate, channels } = gen.read(buf);
    let peak = 0; let power = 0; let jump = 0;
    for (let i = 0; i < samples.length; i++) { const v = samples[i]; peak = Math.max(peak, Math.abs(v)); power += v * v; if (i) jump = Math.max(jump, Math.abs(v - samples[i - 1])); }
    const facts = { seconds: samples.length / rate, rate, channels, peak, rms: Math.sqrt(power / samples.length), edges: Math.max(Math.abs(samples[0]), Math.abs(samples[samples.length - 1])), jump, ko: Math.round(buf.length / 1024) };
    check('musique de l’accueil : exactement ce que produit le script de synthèse (aucun fichier tiers), seule dans son dossier',
      buf.equals(gen.wav([...gen.MUSIC.welcome()], gen.MUSIC_RATE)) && fs.readdirSync(path.dirname(file)).join() === 'welcome.wav');
    check('musique de l’accueil : sept secondes, mono, plus basse que les sons d’interface, crête à −6 dB au plus, début et fin à zéro, aucun claquement',
      facts.seconds === 7 && facts.channels === 1 && facts.rate === 22050 && facts.peak <= gen.PEAK + 0.001 && facts.rms < gen.LEVEL && facts.rms > 0.02 && facts.edges < 0.001 && facts.jump < 0.2 && facts.ko < 400, JSON.stringify(facts));
    const S0 = { sounds: store.state.settings.sounds, soundVolume: store.state.settings.soundVolume, welcomed: store.state.window.welcomed };
    store.state.settings.sounds = true;
    store.state.settings.soundVolume = 50;
    const m = sounds.music();
    store.state.settings.soundVolume = 0;
    const m0 = sounds.music();
    store.state.settings.soundVolume = 50;
    check('musique : permise par le réglage « Sons », à 70 % du volume des sons ; volume à zéro : coupée ; jamais jouée pendant les essais', m.on === true && m.volume === 0.35 && m.mute === sounds.QUIET && m0.on === false, JSON.stringify([m, m0]));
    const home = w.activeId;
    const open = async () => {
      const tab = w.openInternal('welcome.html');
      const js = (code) => win.live.get(tab.id).wc.executeJavaScript(code);
      await until(async () => (await js('typeof music === "object" && music.asked === true').catch(() => false)), 'accueil chargé');
      return { tab, js };
    };
    const a = await open();
    const seen = JSON.parse(await a.js(`JSON.stringify({ hidden: music.button.hidden, pressed: music.button.getAttribute('aria-pressed'), title: music.button.title, src: music.audio ? music.audio.src : '', volume: music.audio ? music.audio.volume : -1, paused: music.audio ? music.audio.paused : null, waves: document.querySelectorAll('.orb .wave').length })`));
    check('accueil : la musique est chargée au volume réglé (muette pendant les essais), un bouton permet de la couper',
      seen.hidden === false && seen.pressed === 'true' && seen.title === store.t('welcome.music') && seen.src.endsWith('musique/welcome.wav') && Math.abs(seen.volume - 0.35) < 1e-6 && seen.paused === (sounds.QUIET ? true : seen.paused) && seen.waves === 3, JSON.stringify(seen));
    await a.js('music.button.click()');
    const off = JSON.parse(await a.js(`JSON.stringify({ pressed: music.button.getAttribute('aria-pressed'), paused: music.audio.paused })`));
    check('bouton de la musique : un clic la coupe', off.pressed === 'false' && off.paused === true, JSON.stringify(off));
    w.close(a.tab.id, { ask: false });
    store.state.settings.sounds = false;
    const b = await open();
    const quiet = JSON.parse(await b.js(`JSON.stringify({ hidden: music.button.hidden, audio: !!music.audio })`));
    check('réglage « Sons » coupé : l’accueil reste silencieux, sans bouton ni fichier chargé', quiet.hidden === true && quiet.audio === false, JSON.stringify(quiet));
    w.close(b.tab.id, { ask: false });
    Object.assign(store.state.settings, { sounds: S0.sounds, soundVolume: S0.soundVolume });
    if (S0.welcomed === undefined) delete store.state.window.welcomed; else store.state.window.welcomed = S0.welcomed;
    if (home) w.activate(home);
  }

  // === Changement d'onglet : coupe franche (ANI-24) ========================================
  {
    const { win } = ctx;
    const home = w.activeId;
    const motion0 = win.forceMotion(true); // animations permises : la coupe franche est un choix, pas un repli
    const a = w.newTab('http://127.0.0.1:9/coupe-a').id;
    const b = w.newTab('http://127.0.0.1:9/coupe-b').id;
    await until(() => win.live.has(a) && win.live.has(b) && !win.inFlight(win.live.get(b).view), 'deux onglets vivants');
    const shown = (id) => w.win.contentView.children.includes(win.live.get(id).view);
    const same = (x, y) => x.x === y.x && x.y === y.y && x.width === y.width && x.height === y.height;
    // Les deux lignes viennent de naître (elles glissent en place) : on attend qu'elles soient posées.
    const quiet = "document.getAnimations().filter((x) => x.playState === 'running' && x.effect && x.effect.target && x.effect.target.closest && x.effect.target.closest('#today')).map((x) => x.animationName || x.transitionProperty)";
    await until(async () => (await ui(`document.querySelectorAll('#today .row.tab').length >= 2 && ${quiet}.length === 0`)), 'lignes posées');
    const before = win.motionStats.animated;
    w.activate(a);
    // Lu dans le même tour : rien n'a le temps de s'animer.
    const cut = { a: shown(a), b: shown(b), flight: win.inFlight(win.live.get(a).view), animated: win.motionStats.animated - before, rect: same(win.live.get(a).view.getBounds(), w.contentRect()) };
    check('changement d’onglet : coupe franche — la page choisie est à sa place entière dans le même tour, l’autre est retirée, aucun trajet animé',
      cut.a && !cut.b && !cut.flight && cut.animated === 0 && cut.rect, JSON.stringify(cut));
    await until(() => ui(`(() => { const el = document.querySelector('#today .row.tab.active'); return !!el && el.dataset.id === ${JSON.stringify('ID')}; })()`.replace('"ID"', JSON.stringify(a))), 'ligne choisie');
    const row = await ui(`(async () => { await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))); return ${quiet}; })()`);
    check('changement d’onglet : dans la barre latérale rien ne bouge — au plus le fondu de 150 ms du fond des deux lignes', row.every((x) => x === 'background-color') && row.length <= 2, JSON.stringify(row));
    win.forceMotion(motion0);
    w.close(a, { ask: false });
    w.close(b, { ask: false });
    store.state.archive = store.state.archive.filter((x) => !/\/coupe-[ab]$/.test(x.url || ''));
    if (home) w.activate(home);
  }

  await sleep(0);
  return failed;
};
