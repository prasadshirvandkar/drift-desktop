// Page des téléchargements (src/main/downloads.js) : tous les téléchargements, par jour, avec
// ouvrir, afficher dans le Finder, pause, reprise ou nouvel essai, annuler, et le menu « … ».
// Les noms viennent des sites : posés comme du texte. La liste est relue tant qu'un
// téléchargement avance, et quand la page revient au premier plan.
const $ = (id) => document.getElementById(id);
const make = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };
const SVG = {
  reveal: '<path d="M2.5 5.5h4l1.5 1.5h5.5v6h-11z"/>',
  pause: '<path d="M6 4v8M10 4v8"/>',
  resume: '<path d="M5 3.5v9l7-4.5z"/>',
  cancel: '<path d="M4.5 4.5l7 7M11.5 4.5l-7 7"/>',
  more: '<circle cx="4" cy="8" r=".9"/><circle cx="8" cy="8" r=".9"/><circle cx="12" cy="8" r=".9"/>',
};
let rows = [];
let timer = 0;

applyI18n();
document.title = t('window.downloads');

const size = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1) + ' GB' : n >= 1e6 ? (n / 1e6).toFixed(1) + ' MB' : n >= 1e3 ? Math.round(n / 1e3) + ' KB' : n + ' B');
const siteOf = (u) => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch { return ''; } };
const dayOf = (ms) => {
  const d = new Date(ms);
  const today = new Date();
  const start = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const diff = Math.round((start(today) - start(d)) / 864e5);
  if (diff === 0) return t('history.today');
  if (diff === 1) return t('history.yesterday');
  return d.toLocaleDateString(lang, { weekday: 'long', day: 'numeric', month: 'long' });
};

function status(r) {
  if (r.state === 'progressing') {
    const part = r.total ? `${size(r.received)} / ${size(r.total)}` : size(r.received);
    if (r.paused) return `${t('downloads.paused')} · ${part}`;
    return r.left != null ? `${part} · ${t('downloads.left', { n: Math.max(1, Math.round(r.left)) })}` : part;
  }
  if (r.state === 'completed') return r.exists ? [size(r.total || r.received), siteOf(r.url)].filter(Boolean).join(' · ') : t('downloads.deleted');
  if (r.state === 'cancelled') return t('downloads.cancelled');
  return t('downloads.failed');
}

function button(kind, title, fn) {
  const b = make('button', 'ib');
  b.innerHTML = `<svg viewBox="0 0 16 16">${SVG[kind]}</svg>`; // dessins fixes, écrits ici
  b.title = title;
  b.onclick = (e) => { e.stopPropagation(); fn(e); };
  return b;
}

function line(r) {
  const el = make('div', 'line' + (r.state === 'completed' && r.exists ? ' done' : '') + (r.state === 'completed' && !r.exists ? ' gone' : ''));
  const body = make('div', 'grow');
  const name = make('div', 'name', r.name);
  if (r.state === 'completed' && r.exists) name.onclick = () => O.send('dl:open', r.id);
  const sub = make('div', 'sub' + (r.danger ? ' danger' : ''), status(r));
  body.append(name, sub);
  if (r.state === 'progressing') {
    const bar = make('div', 'bar');
    const fill = make('i');
    fill.style.width = r.total ? `${Math.min(100, (r.received / r.total) * 100).toFixed(1)}%` : '30%';
    bar.append(fill);
    body.append(bar);
  }
  el.append(body);
  const act = (name) => async () => { await O.send(name, r.id); load(); };
  if (r.state === 'progressing') {
    el.append(r.paused ? button('resume', t('dl.resume'), act('dl:resume')) : button('pause', t('dl.pause'), act('dl:pause')));
    el.append(button('cancel', t('dl.cancel'), act('dl:cancel')));
  } else if (r.state !== 'completed') {
    el.append(button('resume', t(r.canResume ? 'dl.resume' : 'dl.retry'), act('dl:resume')));
  } else if (r.exists) {
    el.append(button('reveal', t('lib.reveal'), act('dl:reveal')));
  }
  el.append(button('more', t('downloads.more'), async () => { await O.send('dl:menu', r.id); load(); }));
  return el;
}

function draw() {
  const box = $('list');
  box.textContent = '';
  const q = $('q').value.trim().toLowerCase();
  const shown = rows.filter((r) => !q || r.name.toLowerCase().includes(q) || r.url.toLowerCase().includes(q));
  if (!shown.length) { box.append(make('div', 'empty', t(q ? 'history.none' : 'downloads.empty'))); return; }
  let day = '';
  let card = null;
  for (const r of shown) {
    const d = dayOf(r.at);
    if (d !== day) { day = d; box.append(make('h2', '', d)); card = make('div', 'card'); box.append(card); }
    card.append(line(r));
  }
  $('clear').disabled = !rows.some((r) => r.state !== 'progressing');
}

async function load() {
  rows = (await O.send('dl:list')) || [];
  rows.sort((a, b) => b.at - a.at);
  draw();
  clearTimeout(timer);
  // Relue chaque seconde seulement tant qu'un téléchargement avance.
  if (rows.some((r) => r.state === 'progressing') && !document.hidden) timer = setTimeout(load, 1000);
}

$('q').addEventListener('input', draw);
$('clear').onclick = async () => { await O.send('dl:clear'); load(); };
$('folder').onclick = () => O.send('command', 'downloadsFolder');
document.addEventListener('visibilitychange', () => { if (!document.hidden) load(); });
load();
