// IA sur l'appareil (native/ai.swift, modèle de langue d'Apple) : un programme lancé au premier
// besoin, qui reçoit une question par ligne JSON et y répond de même. Il s'arrête de lui-même
// après IDLE_MS sans question, pour ne rien garder en mémoire. Rien ne part sur le réseau.
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { app } = require('electron');

const IDLE_MS = 90e3;
const TIMEOUT_MS = 90e3; // une question qui ne revient pas (modèle occupé, programme bloqué)

const helperPath = () => (app.isPackaged ? path.join(path.dirname(process.execPath), 'drift-ai') : process.env.DRIFT_AI || '');
const present = () => process.platform === 'darwin' && !!helperPath() && fs.existsSync(helperPath());

let proc = null;
let seq = 0;
let idle = null;
let known = null; // { available, reason }, une fois demandé
const waiting = new Map(); // id -> { resolve, reject, timer }

function stop() {
  clearTimeout(idle);
  idle = null;
  if (proc) { try { proc.kill(); } catch {} }
  proc = null;
}

function fail(err) {
  for (const [, w] of waiting) { clearTimeout(w.timer); w.reject(err); }
  waiting.clear();
}

function start() {
  if (proc) return proc;
  const p = spawn(helperPath(), [], { stdio: ['pipe', 'pipe', 'ignore'] });
  proc = p;
  let out = '';
  p.stdout.on('data', (d) => {
    out += d;
    let i;
    while ((i = out.indexOf('\n')) >= 0) {
      const line = out.slice(0, i);
      out = out.slice(i + 1);
      let msg = null;
      try { msg = JSON.parse(line); } catch { continue; }
      const w = waiting.get(msg.id);
      if (!w) continue;
      waiting.delete(msg.id);
      clearTimeout(w.timer);
      if (msg.error) w.reject(new Error(String(msg.error).slice(0, 200))); else w.resolve(msg);
    }
  });
  p.stdin.on('error', () => {});
  p.on('exit', () => { if (proc === p) proc = null; fail(new Error('drift-ai stopped')); });
  p.on('error', () => { if (proc === p) proc = null; fail(new Error('drift-ai failed to start')); });
  return p;
}

// Une question au programme ; la promesse rend sa réponse (sans `id`).
function ask(task, extra = {}) {
  if (!present()) return Promise.reject(new Error('drift-ai missing'));
  let p;
  try { p = start(); } catch (err) { return Promise.reject(err); }
  clearTimeout(idle);
  const id = ++seq;
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => { waiting.delete(id); reject(new Error('drift-ai timeout')); }, TIMEOUT_MS);
    waiting.set(id, {
      resolve: (m) => { resolve(m); if (!waiting.size) idle = setTimeout(stop, IDLE_MS); },
      reject: (e) => { reject(e); if (!waiting.size) idle = setTimeout(stop, IDLE_MS); },
      timer,
    });
    p.stdin.write(JSON.stringify({ id, task, ...extra }) + '\n');
  });
}

// Le modèle est-il utilisable ici ? (macOS 26 ou plus, Apple Intelligence activée.) Gardé une fois su ;
// `refresh` repose la question (l'utilisateur a pu activer Apple Intelligence entre-temps).
async function available({ refresh = false } = {}) {
  if (!present()) return false;
  if (known && !refresh) return known.available;
  try { const r = await ask('status'); known = { available: !!r.available, reason: String(r.reason || '') }; } catch { known = { available: false, reason: 'error' }; }
  return known.available;
}

const tabsOf = (list) => list.slice(0, 40).map((t) => ({ title: String(t.title || '').slice(0, 160), host: String(t.host || '').slice(0, 80) }));

// Dossiers proposés pour ces onglets : [{ name, items: [index…] }], chaque index une seule fois.
async function group(list) {
  const r = await ask('group', { tabs: tabsOf(list) });
  const seen = new Set();
  const out = [];
  for (const g of Array.isArray(r.groups) ? r.groups : []) {
    const name = String((g && g.name) || '').replace(/\s+/g, ' ').trim().slice(0, 32);
    const items = (Array.isArray(g && g.items) ? g.items : []).filter((i) => Number.isInteger(i) && i >= 0 && i < list.length && !seen.has(i));
    items.forEach((i) => seen.add(i));
    if (name && items.length) out.push({ name, items });
  }
  return out;
}

// Noms courts, dans l'ordre des onglets ; null quand le modèle n'en rend pas autant.
async function label(list) {
  const r = await ask('label', { tabs: tabsOf(list) });
  const labels = Array.isArray(r.labels) ? r.labels.map((s) => String(s || '').replace(/\s+/g, ' ').trim().slice(0, 48)) : [];
  return labels.length === Math.min(list.length, 40) ? labels : null;
}

// Une description en langue naturelle (« la recette vue la semaine dernière ») devient des mots à
// chercher et une durée : { terms, withinDays }. L'historique n'est jamais donné au modèle.
async function historyQuery(query) {
  const r = await ask('historyQuery', { query: String(query || '').slice(0, 300) });
  const terms = (Array.isArray(r.terms) ? r.terms : []).map((s) => String(s || '').toLowerCase().trim().slice(0, 40)).filter(Boolean).slice(0, 6);
  const withinDays = Number.isInteger(r.withinDays) && r.withinDays > 0 ? Math.min(r.withinDays, 3650) : 0;
  return { terms, withinDays };
}

app.on('will-quit', stop);

module.exports = { available, group, label, historyQuery, stop, present, get reason() { return known ? known.reason : ''; } };
