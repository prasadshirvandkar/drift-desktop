// Réglages de confidentialité du réseau, appliqués au lancement et à chaque changement
// (main.js `broadcastSettings`).
// - DNS sécurisé (`secureDns`) : « auto » passe au DNS chiffré (DNS over HTTPS) quand le
//   résolveur du système le permet, sinon reste en clair ; un fournisseur nommé impose le
//   DNS chiffré chez lui, sans repli ; « off » laisse le DNS du système.
const { app } = require('electron');
const { store } = require('./store');

const DNS = {
  cloudflare: ['https://chrome.cloudflare-dns.com/dns-query'],
  google: ['https://dns.google/dns-query{?dns}'],
  quad9: ['https://dns.quad9.net/dns-query'],
};
const DNS_MODES = ['auto', 'off', ...Object.keys(DNS)];

const applied = { dns: null };

// { secureDnsMode, secureDnsServers } pour app.configureHostResolver.
function dnsOptions(mode) {
  if (mode === 'off') return { secureDnsMode: 'off', secureDnsServers: [] };
  if (Object.hasOwn(DNS, mode)) return { secureDnsMode: 'secure', secureDnsServers: DNS[mode] };
  return { secureDnsMode: 'automatic', secureDnsServers: [] };
}

function applyDns() {
  const mode = DNS_MODES.includes(store.state.settings.secureDns) ? store.state.settings.secureDns : 'auto';
  if (applied.dns === mode) return;
  try {
    app.configureHostResolver(dnsOptions(mode));
    applied.dns = mode;
  } catch (err) { console.error('[orbe] DNS sécurisé', err.message); }
}

function apply() {
  if (!app.isReady()) return;
  applyDns();
}

module.exports = { apply, dnsOptions, DNS, DNS_MODES, applied };
