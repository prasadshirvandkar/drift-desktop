// Page d'historique (src/main/history.js). Les titres et adresses viennent des pages : posés
// comme du texte, jamais comme du HTML.
const $ = (id) => document.getElementById(id);
const make = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };
let rows = [];
let more = false;
let seq = 0;

applyI18n();
document.title = t('history.title');

const dayOf = (ms) => {
  const d = new Date(ms);
  const today = new Date();
  const start = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const diff = Math.round((start(today) - start(d)) / 864e5);
  if (diff === 0) return t('history.today');
  if (diff === 1) return t('history.yesterday');
  return d.toLocaleDateString(lang, { weekday: 'long', day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' });
};

function line(r) {
  const el = make('div', 'line');
  const img = make('img', 'fav');
  if (/^(https?:|data:image\/)/.test(r.favicon)) img.src = r.favicon; else img.classList.add('none');
  img.alt = '';
  img.onerror = () => { img.removeAttribute('src'); img.classList.add('none'); };
  const time = make('span', 'time', new Date(r.last).toLocaleTimeString(lang, { hour: '2-digit', minute: '2-digit' }));
  const body = make('div', 'grow');
  const name = make('div', 'name', r.title || r.host || r.url);
  name.title = r.url;
  name.onclick = (e) => O.send('history:open', { url: r.url, background: modKey(e) });
  body.append(name, make('div', 'sub', r.host));
  const x = make('button', 'x', '×');
  x.title = t('history.remove');
  x.onclick = async () => { await O.send('history:remove', [r.url]); rows = rows.filter((y) => y.url !== r.url); draw(); };
  el.append(img, time, body, x);
  return el;
}

function draw() {
  const box = $('list');
  box.textContent = '';
  if (!rows.length) { box.append(make('div', 'empty', t($('q').value.trim() ? 'history.none' : 'history.empty'))); $('more').hidden = true; return; }
  let day = '';
  let card = null;
  for (const r of rows) {
    const d = dayOf(r.last);
    if (d !== day) { day = d; box.append(make('h2', '', d)); card = make('div', 'card'); box.append(card); }
    card.append(line(r));
  }
  $('more').hidden = !more;
}

async function load(append = false) {
  const mine = ++seq;
  const q = $('q').value;
  if (!append && q.trim().split(/\s+/).length >= 3) $('hint').textContent = t('history.thinking');
  const res = await O.send('history:list', { q, before: append && rows.length ? rows[rows.length - 1].last : 0 });
  if (mine !== seq || !res) return;
  rows = append ? rows.concat(res.entries) : res.entries;
  more = !!res.more;
  const hint = $('hint');
  hint.textContent = '';
  if (res.ai) {
    hint.append(t('history.aiLooked') + ' ');
    hint.append(make('b', '', res.ai.terms.join(', ')));
    if (res.ai.withinDays) hint.append(' · ' + t('history.aiWithin', { n: res.ai.withinDays }));
  }
  draw();
}

let timer = 0;
$('q').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => load(), 250); });
$('q').addEventListener('keydown', (e) => { if (e.key === 'Enter') { clearTimeout(timer); load(); } });
$('more').onclick = () => load(true);
$('clear').onchange = async () => {
  const v = $('clear').value;
  $('clear').value = '';
  if (v && await O.send('history:clear', v)) load();
};
load();
$('q').focus();
