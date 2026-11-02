// Moteur de filtres au format EasyList / uBlock (règles réseau et masquage d'éléments).
// Les listes ne sont pas livrées avec Drift (leurs licences ne le permettent pas) : elles
// sont téléchargées sur le Mac (src/main/filter-lists.js). Sans elles, src/main/adblock.js
// garde son blocage par nom de domaine.
//
// Pris en charge :
//   - règles réseau : `||hôte^chemin`, `|début`, `fin|`, `*`, `^`, sous-chaîne ;
//     exceptions `@@` ; options third-party / 1p / 3p, domain= (from=), types de
//     ressource (et leur négation), important, badfilter, document / elemhide /
//     generichide sur les exceptions ;
//   - masquage : `##sélecteur`, `site##sélecteur`, `~site`, exceptions `#@#`.
// Écarté (la règle entière est ignorée, jamais appliquée de travers) : expressions
// régulières, redirect / csp / removeparam et autres options qui réécrivent, scriptlets
// (`##+js`), filtres procéduraux (:has-text, :xpath…), filtrage HTML (`##^`).
//
// Le module ne dépend pas d'Electron : tests/filters.test.js le teste avec Node seul.

const TYPES = {
  script: 'script', image: 'image', stylesheet: 'stylesheet', css: 'stylesheet', object: 'object',
  xmlhttprequest: 'xhr', xhr: 'xhr', subdocument: 'subFrame', frame: 'subFrame', ping: 'ping', beacon: 'ping',
  media: 'media', font: 'font', websocket: 'webSocket', other: 'other',
};
const ELECTRON_TYPE = { mainFrame: 'document', subFrame: 'subFrame', stylesheet: 'stylesheet', script: 'script', image: 'image', font: 'font', object: 'object', xhr: 'xhr', ping: 'ping', cspReport: 'other', media: 'media', webSocket: 'webSocket', other: 'other' };
const IGNORED = new Set(['match-case', 'all', 'strict1p', 'strict3p']);
const PROCEDURAL = /:(-abp-|has-text|xpath|upward|remove|style|matches-css|matches-path|matches-attr|matches-media|matches-prop|min-text-length|watch-attr|others|if|if-not|nth-ancestor|contains)\b/;
const SIMPLE = { important: false }; // une règle `||hôte^` de la table `hosts`
const SEP = '(?:[^a-z0-9_\\-.%]|$)';

const hostOf = (url) => { const m = /^[a-z][a-z0-9+.-]*:\/\/([^/?#:]+)/i.exec(url); return m ? m[1].toLowerCase() : ''; };
// L'hôte et ses parents : a.b.c.fr, b.c.fr, c.fr, fr.
function* suffixes(host) {
  let h = host;
  for (;;) { yield h; const i = h.indexOf('.'); if (i < 0) return; h = h.slice(i + 1); }
}
const onDomain = (host, d) => host === d || host.endsWith('.' + d);

// `domain=a.fr|~b.a.fr` → { yes: [...], no: [...] } ; null si l'option est vide.
function domainList(text, sep) {
  const yes = [];
  const no = [];
  for (let d of text.split(sep)) {
    d = d.trim().toLowerCase();
    if (!d) continue;
    if (d.endsWith('.*')) return undefined; // « site.* » : non pris en charge
    if (d[0] === '~') no.push(d.slice(1)); else yes.push(d);
  }
  return { yes, no };
}
function domainOk(list, host) {
  if (!list) return true;
  if (list.no.some((d) => onDomain(host, d))) return false;
  return !list.yes.length || list.yes.some((d) => onDomain(host, d));
}

// --- Règles réseau ----------------------------------------------------------------
// Rend { pattern, exception, important, party, types, notTypes, domains, special } ou null.
function parseNetwork(line) {
  let s = line;
  const exception = s.startsWith('@@');
  if (exception) s = s.slice(2);
  let opts = '';
  const dollar = s.lastIndexOf('$');
  if (dollar >= 0 && !/^\/.*\/$/.test(s)) { opts = s.slice(dollar + 1); s = s.slice(0, dollar); }
  if (/^\/.*\/$/.test(s) && s.length > 2) return null; // expression régulière
  const rule = { pattern: s.toLowerCase(), exception, important: false, party: 0, types: null, notTypes: null, domains: null, special: null };
  if (opts) {
    for (const raw of opts.split(',')) {
      const o = raw.trim().toLowerCase();
      if (!o) continue;
      const [name, value] = o.split('=', 2);
      if (IGNORED.has(name)) continue;
      if (name === 'badfilter') return null;
      if (name === 'important') { rule.important = true; continue; }
      if (name === 'third-party' || name === '3p' || name === '~first-party' || name === '~1p') { rule.party = 3; continue; }
      if (name === '~third-party' || name === '~3p' || name === 'first-party' || name === '1p') { rule.party = 1; continue; }
      if (name === 'domain' || name === 'from') { rule.domains = domainList(value || '', '|'); if (rule.domains === undefined) return null; continue; }
      if (exception && ['document', 'doc', 'elemhide', 'ehide', 'generichide', 'ghide'].includes(name)) {
        rule.special = (rule.special || new Set());
        rule.special.add(name === 'doc' ? 'document' : name === 'ehide' ? 'elemhide' : name === 'ghide' ? 'generichide' : name);
        continue;
      }
      if (name === 'document' || name === 'doc') { rule.types = rule.types || new Set(); rule.types.add('document'); continue; }
      const neg = name[0] === '~';
      const type = TYPES[neg ? name.slice(1) : name];
      if (!type) return null; // option inconnue (redirect, csp, removeparam…) : règle écartée
      const key = neg ? 'notTypes' : 'types';
      rule[key] = rule[key] || new Set();
      rule[key].add(type);
    }
  }
  // Une exception spéciale (document, elemhide…) n'est pas une exception réseau ordinaire.
  if (!rule.pattern || rule.pattern === '*' || rule.pattern === '|' || rule.pattern === '||') {
    if (!rule.domains && !rule.special) return null; // « tout bloquer » : jamais
    rule.pattern = '*';
  }
  return rule;
}

// Le texte du motif → une fonction (url en minuscules) → bool, compilée à la première utilisation.
function matcher(rule) {
  if (rule.test) return rule.test;
  const p = rule.pattern;
  if (p === '*') return (rule.test = () => true);
  if (!/[*^|]/.test(p)) return (rule.test = (u) => u.includes(p));
  let re = '';
  let i = 0;
  if (p.startsWith('||')) { re = '^[a-z][a-z0-9+.-]*:\\/\\/(?:[^/?#]*\\.)?'; i = 2; } else if (p[0] === '|') { re = '^'; i = 1; }
  let end = p.length;
  let tail = '';
  if (p.endsWith('|') && end > i) { end -= 1; tail = '$'; }
  for (; i < end; i++) {
    const c = p[i];
    if (c === '*') re += '.*';
    else if (c === '^') re += SEP;
    else re += c.replace(/[.+?${}()[\]\\/|]/g, '\\$&');
  }
  let compiled;
  try { compiled = new RegExp(re + tail); } catch { return (rule.test = () => false); }
  return (rule.test = (u) => compiled.test(u));
}

// Hôte d'une règle `||hôte^…` (pour l'index), ou ''.
function ruleHost(p) {
  if (!p.startsWith('||')) return '';
  const m = /^\|\|([a-z0-9.-]+)(?=[\^/*|]|$)/.exec(p);
  return m && m[1].includes('.') ? m[1].replace(/\.$/, '') : '';
}
// Mot le plus long du motif, entier (non coupé par un `*` ni par le bord d'une sous-chaîne).
function ruleToken(p) {
  let best = '';
  const re = /[a-z0-9%]{3,}/g;
  let m;
  while ((m = re.exec(p))) {
    const a = m.index;
    const b = a + m[0].length;
    const before = a === 0 ? (p.startsWith('|') ? '|' : '') : p[a - 1];
    const after = b === p.length ? (p.endsWith('|') ? '|' : '') : p[b];
    if (before === '*' || after === '*' || before === '' || after === '') continue;
    if (m[0].length > best.length) best = m[0];
  }
  return best;
}

// --- Masquage ---------------------------------------------------------------------
// `site1,~site2##.pub` → { domains, selector, exception } ou null.
function parseCosmetic(line) {
  const m = /^([^#]*)#(@?)#(.+)$/.exec(line);
  if (!m) return null;
  const selector = (' ' + m[3].trim()).slice(1); // copie : ne retient pas le texte de la liste entière
  if (!selector || selector[0] === '+' || selector[0] === '^' || PROCEDURAL.test(selector) || /^(\?|\$|%)/.test(m[2] + selector)) return null;
  if (selector.includes('{') || selector.includes('}')) return null; // un sélecteur ne doit pas fermer la règle CSS
  const domains = m[1] ? domainList(m[1], ',') : null;
  if (domains === undefined) return null;
  return { domains, selector, exception: m[2] === '@' };
}

class Engine {
  constructor() {
    this.hosts = new Map(); // `||hôte^` tout simple (la grande majorité) : hôte -> 0 (partout) ou 3 (tiers seulement)
    this.byHost = new Map(); // hôte -> règles
    this.byToken = new Map(); // mot -> règles
    this.loose = []; // ni hôte ni mot
    this.size = 0;
    this.specials = []; // exceptions document / elemhide / generichide
    this.generic = []; // sélecteurs pour tous les sites (sauf exclus)
    this.genericExcluded = new Map(); // sélecteur -> [sites où il ne vaut pas]
    this.bySite = new Map(); // site -> sélecteurs
    this.siteExceptions = new Map(); // site -> Set(sélecteurs à ne pas masquer)
    this.cache = new Map(); // site -> feuille de style
  }

  // Une ligne de liste. Rend true si elle a donné une règle.
  add(raw) {
    const line = raw.trim();
    if (!line || line[0] === '!' || line[0] === '[') return false;
    if (/#@?#/.test(line) || /#[?$%]#|#@[?$%]#/.test(line)) {
      const c = parseCosmetic(line);
      if (!c) return false;
      this.addCosmetic(c);
      return true;
    }
    const r = parseNetwork(line);
    if (!r) return false;
    this.size += 1;
    if (r.special) { this.specials.push(r); return true; }
    if (!r.exception && !r.important && !r.types && !r.notTypes && !r.domains && r.party !== 1 && /^\|\|[a-z0-9.-]+\^$/.test(r.pattern)) {
      const h = r.pattern.slice(2, -1);
      const was = this.hosts.get(h);
      this.hosts.set(h, was === 0 || r.party === 0 ? 0 : 3);
      return true;
    }
    const host = ruleHost(r.pattern);
    if (host) return push(this.byHost, host, r);
    const token = ruleToken(r.pattern);
    if (token) return push(this.byToken, token, r);
    this.loose.push(r);
    return true;
  }

  addCosmetic({ domains, selector, exception }) {
    this.cache.clear();
    this.generalCss = null;
    if (exception) {
      for (const d of domains ? domains.yes : []) push(this.siteExceptions, d, selector, true);
      return;
    }
    if (!domains || !domains.yes.length) {
      // `:has()` dans une liste pour tous les sites coûte cher à chaque page : écarté.
      if (selector.includes(':has(')) return;
      this.generic.push(selector);
      if (domains && domains.no.length) this.genericExcluded.set(selector, domains.no);
      return;
    }
    for (const d of domains.yes) push(this.bySite, d, { selector, no: domains.no });
  }

  // Ajoute un texte de liste entier ; rend le nombre de règles retenues.
  // `$badfilter` annule la règle identique (sans cette option), où qu'elle soit dans la liste.
  addList(text) {
    const lines = String(text).split(/\r?\n/);
    const bad = new Set();
    for (const l of lines) {
      if (!l.includes('badfilter')) continue;
      const k = l.trim().replace(/([$,])badfilter(?=,|$)/, '$1').replace(/[$,]$/, '').replace('$,', '$');
      if (k !== l.trim()) bad.add(k);
    }
    let n = 0;
    for (const line of lines) if (!(bad.size && bad.has(line.trim())) && this.add(line)) n += 1;
    return n;
  }

  candidates(url, host) {
    const out = [];
    for (const h of suffixes(host)) { const l = this.byHost.get(h); if (l) out.push(...l); }
    const seen = new Set();
    const re = /[a-z0-9%]{3,}/g;
    let m;
    while ((m = re.exec(url))) {
      if (seen.has(m[0])) continue;
      seen.add(m[0]);
      const l = this.byToken.get(m[0]);
      if (l) out.push(...l);
    }
    if (this.loose.length) out.push(...this.loose);
    return out;
  }

  // La règle s'applique-t-elle à cette requête ?
  applies(r, req) {
    if (r.party === 3 && !req.thirdParty) return false;
    if (r.party === 1 && req.thirdParty) return false;
    if (r.types && !r.types.has(req.type)) return false;
    if (!r.types && req.type === 'document' && !r.exception) return false; // la page elle-même : seulement si la règle le dit
    if (r.notTypes && r.notTypes.has(req.type)) return false;
    if (!domainOk(r.domains, req.firstParty)) return false;
    return matcher(r)(req.url);
  }

  // Exception spéciale pour la page `firstPartyUrl` : 'document', 'elemhide', 'generichide'.
  hasSpecial(kind, pageUrl) {
    const url = String(pageUrl || '').toLowerCase();
    const host = hostOf(url);
    if (!host) return false;
    return this.specials.some((r) => r.special.has(kind) && domainOk(r.domains, host) && matcher(r)(url));
  }

  // { url, type (type Electron), firstPartyUrl, thirdParty } → 'block' | 'allow' | null.
  match({ url, type, firstPartyUrl, thirdParty }) {
    const u = String(url || '').toLowerCase();
    const host = hostOf(u);
    if (!host) return null;
    const req = { url: u, type: ELECTRON_TYPE[type] || 'other', firstParty: hostOf(String(firstPartyUrl || '').toLowerCase()) || host, thirdParty: !!thirdParty };
    let block = null;
    let allow = null;
    for (const h of suffixes(host)) {
      const party = this.hosts.get(h);
      if (party === 0 || (party === 3 && req.thirdParty)) { block = SIMPLE; break; }
    }
    for (const r of this.candidates(u, host)) {
      if (r.exception ? allow : block && !r.important) continue;
      if (!this.applies(r, req)) continue;
      if (r.exception) allow = r;
      else if (!block || r.important) block = r;
      if (block && block.important) return 'block';
    }
    if (!block) return allow ? 'allow' : null;
    if (allow || (firstPartyUrl && this.hasSpecial('document', firstPartyUrl))) return 'allow';
    return 'block';
  }

  // Feuille de style de masquage pour une page (texte CSS, '' si rien). La partie commune à
  // tous les sites est faite une fois ; seuls les sites qui en écartent un sélecteur ont la leur.
  css(pageUrl) {
    const url = String(pageUrl || '').toLowerCase();
    const host = hostOf(url);
    if (!host || this.hasSpecial('document', url) || this.hasSpecial('elemhide', url)) return '';
    const skip = new Set();
    for (const h of suffixes(host)) for (const sel of this.siteExceptions.get(h) || []) skip.add(sel);
    const own = [];
    for (const h of suffixes(host)) {
      for (const { selector, no } of this.bySite.get(h) || []) if (!skip.has(selector) && !no.some((d) => onDomain(host, d))) own.push(selector);
    }
    let generic = '';
    if (!this.hasSpecial('generichide', url)) {
      const excluded = [...this.genericExcluded].some(([, no]) => no.some((d) => onDomain(host, d)));
      if (!skip.size && !excluded) generic = this.genericText();
      else {
        generic = this.cache.get(host);
        if (generic === undefined) {
          generic = rules(this.generic.filter((sel) => !skip.has(sel) && !(this.genericExcluded.get(sel) || []).some((d) => onDomain(host, d))));
          if (this.cache.size > 50) this.cache.clear();
          this.cache.set(host, generic);
        }
      }
    }
    return [rules(own), generic].filter(Boolean).join('\n');
  }

  genericText() {
    if (this.generalCss == null) this.generalCss = rules(this.generic);
    return this.generalCss;
  }

  stats() {
    let network = this.hosts.size;
    for (const l of this.byHost.values()) network += l.length;
    for (const l of this.byToken.values()) network += l.length;
    let cosmetic = this.generic.length;
    for (const l of this.bySite.values()) cosmetic += l.length;
    return { network: network + this.loose.length + this.specials.length, cosmetic };
  }
}

// Une règle par sélecteur : un sélecteur que le moteur ne comprend pas n'annule que la sienne.
const rules = (list) => (list.length ? [...new Set(list)].map((sel) => `${sel}{display:none!important}`).join('\n') : '');

function push(map, key, value, set = false) {
  let l = map.get(key);
  if (!l) { l = set ? new Set() : []; map.set(key, l); }
  if (set) l.add(value); else l.push(value);
  return true;
}

module.exports = { Engine, parseNetwork, parseCosmetic, hostOf };
