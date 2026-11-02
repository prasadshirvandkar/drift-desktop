// Image dans l'image de Drift : côté page web.
//
// Enregistré sur chaque session (src/main/sessions.js), ce script s'exécute dans un
// monde isolé, cadre principal seulement. Il ne fait rien tant que le processus
// principal ne le demande pas (src/main/pip.js). Sur demande, il choisit la vidéo de
// la page, en lit les images, les réduit et les envoie par un MessagePort à la
// fenêtre d'image dans l'image (celle de Drift, ou le lecteur du système). Il reçoit
// sur un second port lecture, pause, sauts et arrêt.
// Une vidéo protégée (DRM) ou venue d'un autre site sans autorisation (CORS) ne
// peut pas être lue : il le dit, et le processus principal se rabat sur l'image dans
// l'image de Chromium.
const { ipcRenderer } = require('electron');

const CHANNEL = 'drift-pip';
const FRAME_MS = 33; // ≈ 30 images par seconde au plus
const STATE_MS = 250;
const IN_FLIGHT = 2; // images envoyées et pas encore affichées : au-delà, on attend

let current = null;

// La vidéo désignée (menu d'une vidéo : attribut posé par le processus principal),
// sinon celle qui joue, sinon la plus grande.
function pickVideo(mark) {
  const all = [...document.querySelectorAll('video')];
  if (mark) {
    const marked = all.find((v) => v.getAttribute('data-drift-pip') === mark);
    if (marked) return marked;
  }
  const usable = all.filter((v) => v.readyState > 1 && v.videoWidth > 0 && !v.disablePictureInPicture);
  const area = (v) => v.clientWidth * v.clientHeight;
  return usable.sort((a, b) => (Number(!b.paused) - Number(!a.paused)) || area(b) - area(a))[0] || null;
}

function stop() {
  if (!current) return;
  const s = current;
  current = null;
  clearInterval(s.frameTimer);
  clearInterval(s.stateTimer);
  try { s.control.postMessage({ type: 'gone' }); } catch {}
  try { s.control.close(); } catch {}
  try { s.frames.close(); } catch {}
}

function start({ mark, maxWidth, transfer }, control, frames) {
  stop();
  const fail = (reason) => { control.postMessage({ type: 'error', reason }); control.close(); frames.close(); };
  const video = pickVideo(mark);
  if (!video) return fail('none');
  if (video.mediaKeys) return fail('protected');
  const canvas = new OffscreenCanvas(2, 2);
  const g = canvas.getContext('2d', { alpha: false });
  const size = () => {
    const w = Math.max(2, Math.min(maxWidth || 720, video.videoWidth) & ~1);
    const h = Math.max(2, Math.round((w * video.videoHeight) / video.videoWidth) & ~1);
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  };
  const grab = () => {
    size();
    g.drawImage(video, 0, 0, canvas.width, canvas.height);
    return g.getImageData(0, 0, canvas.width, canvas.height);
  };
  try { grab(); } catch { return fail('tainted'); } // vidéo d'un autre site, sans CORS
  const s = { video, control, frames, inFlight: 0, last: -1, frameTimer: 0, stateTimer: 0 };
  current = s;
  control.postMessage({ type: 'meta', width: video.videoWidth, height: video.videoHeight, title: document.title });

  frames.onmessage = (e) => { if (e.data && e.data.type === 'ack') s.inFlight = Math.max(0, s.inFlight - 1); };
  s.frameTimer = setInterval(() => {
    if (current !== s) return;
    if (!video.isConnected) { stop(); return; }
    if (s.inFlight >= IN_FLIGHT || !video.videoWidth) return;
    // Rien de neuf (vidéo en pause) : pas de nouvelle image, sauf la toute première.
    if (video.currentTime === s.last && s.last !== -1) return;
    let img;
    try { img = grab(); } catch { stop(); return; }
    s.last = video.currentTime;
    s.inFlight += 1;
    // Handed over to Drift's window without a copy; copied for the macOS window, whose frames go
    // through the main process, which drops messages that transfer a buffer.
    const msg = { type: 'frame', width: img.width, height: img.height, data: img.data.buffer };
    if (transfer) frames.postMessage(msg, [img.data.buffer]); else frames.postMessage(msg);
  }, FRAME_MS);
  const state = () => {
    if (current !== s) return;
    const d = video.duration;
    control.postMessage({ type: 'state', paused: video.paused, ended: video.ended, time: video.currentTime, duration: Number.isFinite(d) ? d : -1, width: video.videoWidth, height: video.videoHeight });
  };
  s.stateTimer = setInterval(state, STATE_MS);
  state();
  control.onmessage = (e) => {
    const m = e.data || {};
    if (current !== s) return;
    if (m.cmd === 'play') video.play().catch(() => {});
    else if (m.cmd === 'pause') video.pause();
    else if (m.cmd === 'toggle') { if (video.paused) video.play().catch(() => {}); else video.pause(); }
    else if (m.cmd === 'skip' && Number.isFinite(m.by)) video.currentTime = Math.max(0, video.currentTime + Math.max(-600, Math.min(600, m.by)));
    else if (m.cmd === 'stop') { stop(); return; }
    state();
  };
}

if (typeof location !== 'undefined' && /^https?:$/.test(location.protocol) && process.isMainFrame) {
  ipcRenderer.on(CHANNEL, (e, msg) => {
    const [control, frames] = e.ports || [];
    if (!control || !frames) return;
    if (msg && msg.cmd === 'start') start(msg, control, frames);
  });
  addEventListener('pagehide', stop);
}
