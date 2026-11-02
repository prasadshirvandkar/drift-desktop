// Gestion des adresses et des cartes (src/main/autofill.js) : liste, ajout, suppression.
// Les cartes n'arrivent ici que masquées (« Visa •••• 4242 ») ; le numéro entier ne quitte
// jamais le processus principal, sauf pour remplir un formulaire après Touch ID.
const $ = (id) => document.getElementById(id);
const make = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };

applyI18n();
document.title = t('af.title');

function row(kind, e) {
  const el = make('div', 'line');
  const body = make('div', 'grow');
  body.append(make('div', 'name', e.label), make('div', 'sub', e.sub));
  const x = make('button', 'x', '×');
  x.title = t('af.remove');
  x.onclick = async () => { await O.send('af:remove', { kind, id: e.id }); load(); };
  el.append(body, x);
  return el;
}

function fill(box, kind, list) {
  box.textContent = '';
  if (!list.length) box.append(make('div', 'empty', t(kind === 'card' ? 'af.noCards' : 'af.noAddresses')));
  for (const e of list) box.append(row(kind, e));
}

async function load() {
  const s = (await O.send('af:list')) || { addresses: [], cards: [] };
  fill($('addresses'), 'address', s.addresses);
  fill($('cards'), 'card', s.cards);
  $('addAddress').disabled = $('addCard').disabled = !s.available;
}

function form(button, f, kind) {
  $(button).onclick = () => { f.hidden = false; f.querySelector('input').focus(); };
  f.querySelector('[data-cancel]').onclick = () => { f.reset(); f.hidden = true; };
  f.onsubmit = async (e) => {
    e.preventDefault();
    const values = Object.fromEntries(new FormData(f));
    if (!(await O.send('af:save', { kind, values }))) { f.classList.add('shake'); setTimeout(() => f.classList.remove('shake'), 400); return; }
    f.reset();
    f.hidden = true;
    load();
  };
}
form('addAddress', $('formAddress'), 'address');
form('addCard', $('formCard'), 'card');
document.addEventListener('visibilitychange', () => { if (!document.hidden) load(); });
load();
