// Fenêtre d'image dans l'image de Drift : dessine les images que la page envoie
// (src/preload/pip.js) et renvoie un accusé de réception pour chacune, pour que la
// page n'en envoie pas plus que la fenêtre n'en peut dessiner.
const canvas = document.getElementById('video');
const g = canvas.getContext('2d', { alpha: false });

applyI18n();

window.addEventListener('message', (e) => {
  if (e.source !== window || e.data !== 'drift-pip-port' || !e.ports[0]) return;
  const port = e.ports[0];
  port.onmessage = (m) => {
    const f = m.data || {};
    if (f.type !== 'frame' || !(f.data instanceof ArrayBuffer) || f.data.byteLength !== f.width * f.height * 4) return;
    if (canvas.width !== f.width || canvas.height !== f.height) { canvas.width = f.width; canvas.height = f.height; }
    g.putImageData(new ImageData(new Uint8ClampedArray(f.data), f.width, f.height), 0, 0);
    port.postMessage({ type: 'ack' });
  };
});

O.on('pip', (s) => {
  document.body.classList.toggle('paused', !!s.paused);
  if (s.title) document.title = s.title;
});

for (const [id, action] of [['close', 'pip:close'], ['back', 'pip:back'], ['play', 'pip:toggle'], ['rew', 'pip:skipBack'], ['fwd', 'pip:skipForward']]) {
  document.getElementById(id).onclick = () => O.send(action);
}
// Espace : lecture / pause ; flèches : ±10 s ; Échap : fermer.
document.addEventListener('keydown', (e) => {
  if (e.key === ' ') { e.preventDefault(); O.send('pip:toggle'); }
  else if (e.key === 'Escape') O.send('pip:close');
  else if (e.key === 'ArrowLeft') O.send('pip:skipBack');
  else if (e.key === 'ArrowRight') O.send('pip:skipForward');
});
