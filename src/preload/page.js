// Gestionnaire de mots de passe : côté page web.
//
// Enregistré sur les sessions de profil (`registerPreloadScript`), ce script
// s'exécute dans un monde isolé : la page ne peut ni le lire, ni l'appeler, ni
// altérer ses objets. Il ne connaît aucun compte enregistré. Son rôle :
//   - signaler au processus principal qu'un champ de connexion a le clavier
//     (la liste des comptes s'affiche alors dans une vue d'Orbe, hors de la page) ;
//   - remplir le formulaire avec le seul compte que l'utilisateur a choisi ;
//   - signaler l'envoi d'un formulaire, pour proposer d'enregistrer.
// Il n'insère rien dans le DOM de la page. Le processus principal ne croit
// rien de ce qu'il dit sur l'origine : voir src/main/passwords.js.
// It also reports a click on one of the page's notifications (`notificationHook`).
const { ipcRenderer, contextBridge } = require('electron');

const CHANNEL = 'orbe-pw';
const NOTIFY_CHANNEL = 'orbe-notify';

function start() {
  const send = (msg) => { try { ipcRenderer.send(CHANNEL, msg); } catch {} };
  const TEXT_TYPES = new Set(['', 'text', 'email', 'tel', 'url', 'number']);
  const wasPassword = new WeakSet(); // champs « afficher le mot de passe » passés en type=text
  // Ce que l'utilisateur a réellement saisi ou collé, par champ :
  // { pw : le champ était de type password à la première saisie, v : la valeur
  // à la dernière saisie }. Un champ rempli par le script de la page, changé de
  // type après coup ou dont la valeur a été remplacée ne propose rien.
  const typed = new WeakMap();
  const userTyped = (el) => { const r = typed.get(el); return !!r && r.v === el.value; };
  const userTypedPassword = (el) => userTyped(el) && typed.get(el).pw;
  // Dernier geste réel de l'utilisateur : un champ ne se signale que s'il vient
  // d'être cliqué, ou atteint au clavier. Un focus() ou un événement fabriqué
  // par la page n'ouvre jamais la liste.
  let gesture = { el: null, key: false, at: 0 };
  let current = null; // dernier champ signalé : { el, kind, user, pass, scope }
  let reported = false;
  let lastUsername = '';
  let watch = null;

  const isInput = (el) => !!el && el.localName === 'input';
  const typeOf = (el) => (el.getAttribute('type') || '').toLowerCase();
  const isPassword = (el) => isInput(el) && (typeOf(el) === 'password' || wasPassword.has(el));
  const isText = (el) => isInput(el) && !isPassword(el) && TEXT_TYPES.has(typeOf(el));
  const tokens = (el) => (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/);
  const hint = (el) => `${el.getAttribute('name') || ''} ${el.id || ''}`.toLowerCase();

  // Visible pour de bon : ni minuscule, ni transparent (lui ou un ancêtre).
  function visible(el) {
    if (!el.isConnected || el.disabled || typeOf(el) === 'hidden' || !el.getClientRects().length) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 8 || r.height < 8) return false;
    const cs = getComputedStyle(el);
    if (cs.visibility === 'hidden' || cs.display === 'none') return false;
    let opacity = 1;
    for (let n = el, depth = 0; n && n.nodeType === 1 && depth < 12; n = n.parentElement, depth++) {
      opacity *= Number(getComputedStyle(n).opacity);
      if (!(opacity >= 0.1)) return false;
    }
    return true;
  }

  // Visible et dans la fenêtre : exigé du champ qui ouvre la liste.
  function onScreen(el) {
    if (!visible(el)) return false;
    const r = el.getBoundingClientRect();
    return r.right > 0 && r.bottom > 0 && r.left < innerWidth && r.top < innerHeight;
  }

  // Zone du formulaire : la balise <form>, sinon le plus petit ancêtre qui
  // contient un mot de passe (applications sans <form>), sinon le document
  // (ou la racine fantôme) du champ.
  function scopeOf(el) {
    if (el.form) return el.form;
    const root = el.getRootNode();
    for (let n = el.parentElement, depth = 0; n && depth < 8; n = n.parentElement, depth++) {
      if (n.querySelector('input[type=password]')) return n;
    }
    return root;
  }

  const inputs = (scope) => [...scope.querySelectorAll('input')];
  const passwordsIn = (scope) => inputs(scope).filter((el) => isPassword(el) && visible(el));

  const USER_RE = /user|login|e-?mail|courriel|identif|ident\b|account|compte|pseudo|phone|mobile|\blog\b|\bid\b/;
  // Champ identifiant associé à un mot de passe : le champ de texte visible
  // qui le précède, de préférence annoncé comme tel.
  function userFor(scope, pw) {
    const before = inputs(scope).filter((el) => isText(el) && visible(el) && (pw.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_PRECEDING));
    return before.find((el) => tokens(el).includes('username'))
      || before.find((el) => tokens(el).includes('email') || typeOf(el) === 'email')
      || [...before].reverse().find((el) => USER_RE.test(hint(el)))
      || before[before.length - 1]
      || null;
  }

  // Identifiant même masqué (seconde étape d'une connexion en deux temps :
  // beaucoup de sites le gardent dans un champ caché).
  function hiddenUsername(scope) {
    const all = inputs(scope).filter((el) => !isPassword(el) && el.value && el.value.length < 200);
    const el = all.find((x) => tokens(x).includes('username'))
      || all.find((x) => (typeOf(x) === 'hidden' || typeOf(x) === 'email' || x.readOnly || !visible(x)) && /user|login|e-?mail|identifier|identifiant|loginfmt/.test(hint(x)) && !/token|csrf|nonce|state|challenge/.test(hint(x)));
    return el ? el.value : '';
  }

  const NOT_LOGIN_RE = /search|query|\bq\b|newsletter|subscri|coupon|promo|comment|recherch/;
  const LOGIN_PAGE_RE = /log-?in|sign-?in|signin|connexion|connect|auth|session|sso|identif|account|compte/;
  // Première étape d'une connexion en deux temps : un identifiant seul.
  function usernameOnly(el, scope) {
    if (typeOf(el) === 'search' || el.getAttribute('role') === 'searchbox' || el.getAttribute('role') === 'combobox') return false;
    const tk = tokens(el);
    if (tk.includes('username') || tk.includes('webauthn')) return true;
    const h = hint(el);
    if (NOT_LOGIN_RE.test(h)) return false;
    if (inputs(scope).filter((x) => isText(x) && visible(x)).length > 2) return false;
    const form = scope.localName === 'form' ? `${scope.getAttribute('action') || ''} ${scope.id || ''} ${scope.getAttribute('name') || ''} ${scope.className || ''}` : '';
    const loginPlace = LOGIN_PAGE_RE.test(form.toLowerCase()) || LOGIN_PAGE_RE.test(location.pathname.toLowerCase()) || LOGIN_PAGE_RE.test(location.hostname);
    if (/user|login|identif|loginfmt|pseudo/.test(h)) return true;
    const emailish = typeOf(el) === 'email' || tk.includes('email') || /e-?mail|courriel/.test(h);
    return emailish && loginPlace;
  }

  // Un mot de passe à créer (inscription, changement) plutôt qu'à saisir.
  const SIGNUP_RE = /sign-?up|signup|register|registration|inscription|inscri|join|create|creer|nouveau-compte|new-account/;
  function isNewPassword(el, pws) {
    const tk = tokens(el);
    if (tk.includes('new-password')) return true;
    if (tk.includes('current-password')) return false;
    if (pws.length === 2) return true;
    if (pws.length >= 3) return el !== pws[0];
    // Un seul champ, sans indication : le formulaire ou l'adresse tranchent.
    const form = el.form ? `${el.form.getAttribute('action') || ''} ${el.form.id || ''} ${el.form.getAttribute('name') || ''}`.toLowerCase() : '';
    return SIGNUP_RE.test(form) || (!LOGIN_PAGE_RE.test(form) && SIGNUP_RE.test(location.pathname.toLowerCase()));
  }

  // Que représente ce champ ? null : rien qui nous concerne.
  function analyze(el, force) {
    if (!isInput(el) || el.disabled || el.readOnly || !onScreen(el)) return null;
    const scope = scopeOf(el);
    const pws = passwordsIn(scope);
    if (isPassword(el)) {
      if (isNewPassword(el, pws)) return { el, kind: 'new-password', user: userFor(scope, el), pass: el, scope };
      return { el, kind: 'password', user: userFor(scope, el), pass: el, scope };
    }
    if (!isText(el)) return null;
    if (pws.length) {
      const pw = pws[0];
      const login = pws.length === 1 && !isNewPassword(pw, pws);
      if ((login && userFor(scope, pw) === el) || force) return { el, kind: 'username', user: el, pass: login ? pw : null, scope };
      return null;
    }
    if (force || usernameOnly(el, scope)) return { el, kind: 'username', user: el, pass: null, scope };
    return null;
  }

  function report(info, menu) {
    current = info;
    reported = !menu;
    const r = info.el.getBoundingClientRect();
    send({
      type: 'focus',
      field: info.kind,
      rect: { x: r.left, y: r.top, w: r.width, h: r.height },
      pass: !!info.pass,
      user: !!info.user && info.user !== info.pass,
      menu: !!menu,
    });
  }

  function hide() {
    if (!reported) return;
    reported = false;
    send({ type: 'blur' });
  }

  const target = (e) => (e.composedPath ? e.composedPath()[0] : e.target);

  // Le champ vient-il d'être désigné par l'utilisateur lui-même ?
  const byUser = (el) => {
    if (Date.now() - gesture.at > 1000) return false;
    if (gesture.key || gesture.el === el) return true;
    // Clic sur le libellé du champ.
    const label = gesture.el && gesture.el.closest ? gesture.el.closest('label') : null;
    return !!label && label.control === el;
  };
  addEventListener('focusin', (e) => {
    const el = target(e);
    const info = e.isTrusted && byUser(el) ? analyze(el) : null;
    if (info) report(info); else hide();
  }, true);
  addEventListener('focusout', hide, true);
  addEventListener('mousedown', (e) => {
    if (!e.isTrusted || e.button !== 0) return;
    const el = target(e);
    gesture = { el, key: false, at: Date.now() };
    // Clic dans le champ déjà actif : la liste se rouvre.
    const info = isInput(el) && el === (el.getRootNode().activeElement) ? analyze(el) : null;
    if (info) report(info);
  }, true);
  // Tabulation : le champ suivant est atteint au clavier.
  addEventListener('keydown', (e) => {
    if (e.isTrusted && e.key === 'Tab') gesture = { el: null, key: true, at: Date.now() };
  }, true);
  // Clic droit : la cible est retenue pour « Remplir un mot de passe… ».
  addEventListener('contextmenu', (e) => {
    const info = e.isTrusted ? analyze(target(e), true) : null;
    if (info) report(info, true);
  }, true);
  addEventListener('scroll', hide, { capture: true, passive: true });
  addEventListener('resize', hide);

  // --- Envoi d'un formulaire -------------------------------------------------
  // Les valeurs sont relevées quand l'utilisateur valide ; le processus
  // principal ne propose d'enregistrer qu'une fois l'envoi confirmé (la page
  // navigue, ou le champ du mot de passe disparaît).
  function arm(scope) {
    const pws = inputs(scope).filter((el) => isPassword(el) && el.value && userTypedPassword(el) && (visible(el) || wasPassword.has(el)));
    if (!pws.length) {
      // Étape « identifiant seul » : on le retient pour la suivante.
      const user = inputs(scope).find((el) => isText(el) && visible(el) && el.value && userTyped(el) && usernameOnly(el, scope));
      if (user) { lastUsername = user.value; send({ type: 'username', username: user.value.slice(0, 300) }); }
      return;
    }
    let pw = pws[0];
    const fresh = pws.find((el) => tokens(el).includes('new-password'));
    if (fresh) pw = fresh;
    else if (pws.length >= 3) pw = pws[1];
    if (pw.value.length > 1000) return;
    const userEl = userFor(scope, pws[0]);
    const username = (userEl && userEl.value) || hiddenUsername(scope) || lastUsername || '';
    if (userEl && userEl.value) lastUsername = userEl.value;
    send({ type: 'armed', username: username.slice(0, 300), password: pw.value });
    clearInterval(watch);
    let ticks = 0;
    watch = setInterval(() => {
      ticks += 1;
      if (!pw.isConnected || !visible(pw)) { clearInterval(watch); send({ type: 'gone' }); } else if (ticks > 60) clearInterval(watch);
    }, 250);
  }

  const SUBMIT_RE = /log ?in|sign ?in|sign ?up|connexion|connecter|connecte|identifier|continu|next|suivant|submit|valider|envoyer|créer|create|register|inscri|enregistrer|confirm|ok\b|go\b|entrer|enter|anmelden|weiter|acceder|entrar|accedi/i;
  function looksLikeSubmit(btn) {
    const type = typeOf(btn);
    if (btn.localName === 'input') return type === 'submit' || type === 'image';
    if (btn.localName === 'button' && btn.form && type !== 'button' && type !== 'reset') return true;
    const text = `${btn.textContent || ''} ${btn.getAttribute('aria-label') || ''} ${btn.id || ''} ${btn.getAttribute('value') || ''}`.slice(0, 200);
    return SUBMIT_RE.test(text);
  }

  addEventListener('input', (e) => {
    const el = target(e);
    if (!e.isTrusted) return;
    if (isInput(el)) {
      const isPw = typeOf(el) === 'password';
      const before = typed.get(el);
      // « Mot de passe » se décide à la première saisie : un champ de texte
      // changé en password par la page n'en devient pas un. L'inverse (bouton
      // « afficher ») reste un mot de passe.
      if (isPw && !before) wasPassword.add(el);
      typed.set(el, { pw: before ? before.pw : isPw, v: el.value });
    }
    // L'utilisateur saisit lui-même : la liste se retire.
    hide();
  }, true);
  addEventListener('submit', (e) => {
    if (e.isTrusted && e.target && e.target.localName === 'form') arm(e.target);
  }, true);
  addEventListener('keydown', (e) => {
    if (!e.isTrusted || e.key !== 'Enter') return;
    const el = target(e);
    if (isInput(el)) arm(scopeOf(el));
  }, true);
  addEventListener('click', (e) => {
    if (!e.isTrusted) return;
    const el = target(e);
    const btn = el && el.closest ? el.closest('button, input[type=submit], input[type=image], input[type=button], [role=button], a') : null;
    if (!btn || !looksLikeSubmit(btn)) return;
    arm(btn.form || (current && current.scope && current.scope.isConnected ? current.scope : btn.getRootNode()));
  }, true);

  // --- Remplissage -----------------------------------------------------------
  const valueSetter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  function setValue(el, value) {
    valueSetter.call(el, value);
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }

  ipcRenderer.on(CHANNEL, (e, msg) => {
    if (!msg || !current || !current.el.isConnected) return;
    if (msg.type === 'fill') {
      if (typeof msg.username === 'string' && current.user && current.user !== current.pass && current.user.isConnected) {
        setValue(current.user, msg.username);
        lastUsername = msg.username;
      }
      if (typeof msg.password === 'string' && current.pass && current.pass.isConnected) {
        wasPassword.add(current.pass);
        setValue(current.pass, msg.password);
      }
    } else if (msg.type === 'generated' && typeof msg.password === 'string') {
      // Nouveau mot de passe et sa confirmation, pas l'éventuel « mot de passe actuel ».
      const pws = passwordsIn(current.scope);
      for (const el of pws) {
        if (!isNewPassword(el, pws) && el !== current.el) continue;
        wasPassword.add(el);
        setValue(el, msg.password);
      }
      const user = userFor(current.scope, current.el);
      send({ type: 'generated', username: ((user && user.value) || '').slice(0, 300) });
    }
    reported = false;
  });
}

// Adresses et cartes (src/main/autofill.js) : le champ cliqué se signale, la liste
// vient d'un menu natif ; le choix remplit tous les champs reconnus du formulaire.
// À l'envoi, ce qui a été saisi est proposé à l'enregistrement. Le code de sécurité
// d'une carte n'est ni rempli ni envoyé.
const AF_CHANNEL = 'orbe-af';
function startAutofill() {
  const send = (msg) => { try { ipcRenderer.send(AF_CHANNEL, msg); } catch {} };
  const TOKENS = new Set(['name', 'given-name', 'family-name', 'organization', 'email', 'tel', 'street-address', 'address-line1', 'address-line2', 'address-level2', 'address-level1', 'postal-code', 'country', 'country-name', 'cc-name', 'cc-number', 'cc-exp', 'cc-exp-month', 'cc-exp-year', 'cc-csc']);
  // Sans attribut autocomplete : d'après le nom, l'identifiant ou l'étiquette.
  const GUESS = [
    ['cc-csc', /cvc|cvv|csc|security.?code|cryptogram/],
    ['cc-number', /card.?num|cc.?num|cardnumber|numero.?carte|kartennummer|credit.?card|\bpan\b/],
    ['cc-name', /(card|cc).?(holder|name|owner)|name.?on.?card|titulaire/],
    ['cc-exp-month', /(exp|expir).*(month|mm\b|mois)|cc.?month/],
    ['cc-exp-year', /(exp|expir).*(year|yy|annee)|cc.?year/],
    ['cc-exp', /expir|exp.?date|valid.?(thru|until)|\bmm.?\/?.?yy/],
    ['given-name', /first.?name|given.?name|fname|prenom|vorname/],
    ['family-name', /last.?name|family.?name|surname|lname|nom.?de.?famille|nachname/],
    ['email', /e-?mail|courriel/],
    ['tel', /phone|tel\b|telephone|mobile|portable/],
    ['organization', /company|organi[sz]ation|societe|firma|business/],
    ['address-line2', /address.?(line)?.?2|addr2|apartment|suite|appartement|complement/],
    ['street-address', /address|street|addr|adresse|rue|strasse|anschrift/],
    ['postal-code', /zip|postal|post.?code|plz|code.?postal|cp\b/],
    ['address-level2', /city|town|ville|stadt|ort\b|locality/],
    ['address-level1', /state|province|region|county/],
    ['country', /country|pays|land\b/],
    ['name', /full.?name|\bname\b|\bnom\b/],
  ];
  const typeOf = (el) => (el.getAttribute('type') || '').toLowerCase();
  const labelOf = (el) => {
    let s = `${el.getAttribute('name') || ''} ${el.id || ''} ${el.getAttribute('placeholder') || ''} ${el.getAttribute('aria-label') || ''}`;
    if (el.labels && el.labels[0]) s += ' ' + el.labels[0].textContent;
    return s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').slice(0, 300);
  };
  function fieldOf(el) {
    if (!el || (el.localName !== 'input' && el.localName !== 'select' && el.localName !== 'textarea')) return null;
    if (el.localName === 'input' && !['', 'text', 'email', 'tel', 'number'].includes(typeOf(el))) return null;
    const ac = (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/).filter((x) => TOKENS.has(x));
    if (ac.length) return ac[ac.length - 1] === 'country-name' ? 'country' : ac[ac.length - 1];
    const h = labelOf(el);
    if (/search|recherche|coupon|promo|captcha|user.?name|login|password/.test(h)) return null;
    for (const [f, re] of GUESS) if (re.test(h)) return f;
    return null;
  }
  const kindOf = (f) => (f && f.startsWith('cc-') ? 'card' : f ? 'address' : null);
  const scopeOf = (el) => el.form || el.getRootNode();
  const fieldsIn = (scope, kind) => [...scope.querySelectorAll('input, select, textarea')].map((el) => ({ el, f: fieldOf(el) })).filter((x) => x.f && kindOf(x.f) === kind && x.el.getClientRects().length);

  let gesture = { el: null, at: 0 };
  let shown = null;
  addEventListener('pointerdown', (e) => { if (e.isTrusted) gesture = { el: e.composedPath()[0], at: Date.now() }; }, true);
  addEventListener('keydown', (e) => { if (e.isTrusted && e.key === 'Tab') gesture = { el: null, at: Date.now() }; }, true);
  function signal(el) {
    const f = fieldOf(el);
    const kind = kindOf(f);
    if (!kind || f === 'cc-csc' || el.value) return;
    // Seulement après un vrai geste : un focus() de la page n'ouvre rien.
    if (Date.now() - gesture.at > 800 || (gesture.el && gesture.el !== el && !el.contains(gesture.el))) return;
    if (fieldsIn(scopeOf(el), kind).length < (kind === 'card' ? 1 : 2)) return;
    shown = el;
    const r = el.getBoundingClientRect();
    send({ type: 'focus', kind, main: process.isMainFrame, rect: { x: r.left, y: r.top, h: r.height } });
  }
  // Le focus ouvre la liste ; un clic de plus dans le champ déjà actif la rouvre.
  let focused = { el: null, at: 0 };
  addEventListener('focusin', (e) => { if (!e.isTrusted) return; const el = e.composedPath()[0]; focused = { el, at: Date.now() }; signal(el); }, true);
  addEventListener('click', (e) => { const el = e.composedPath()[0]; if (e.isTrusted && el === document.activeElement && !(focused.el === el && Date.now() - focused.at < 500)) signal(el); }, true);

  const inputSetter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  const areaSetter = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set;
  const selectSetter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set;
  function put(el, value) {
    if (el.localName === 'select') {
      const want = String(value).toLowerCase();
      const opt = [...el.options].find((o) => o.value.toLowerCase() === want || o.textContent.trim().toLowerCase() === want)
        || [...el.options].find((o) => Number(o.value) && Number(o.value) === Number(value));
      if (!opt) return;
      selectSetter.call(el, opt.value);
    } else (el.localName === 'textarea' ? areaSetter : inputSetter).call(el, value);
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function valueFor(f, v, el) {
    if (f === 'cc-exp') return v['cc-exp-month'] && v['cc-exp-year'] ? `${v['cc-exp-month']}/${el.maxLength >= 7 || /yyyy|aaaa/i.test(labelOf(el)) ? v['cc-exp-year'] : v['cc-exp-year'].slice(-2)}` : '';
    if (f === 'cc-exp-year' && el.localName !== 'select' && el.maxLength === 2) return (v[f] || '').slice(-2);
    if (f === 'cc-exp-year' && el.localName === 'select' && ![...el.options].some((o) => o.value === v[f])) return (v[f] || '').slice(-2);
    if (f === 'street-address' && el.localName === 'input') return v['address-line1'] || '';
    return v[f] || '';
  }
  ipcRenderer.on(AF_CHANNEL, (e, msg) => {
    if (!msg || msg.type !== 'fill' || !shown || !shown.isConnected || !msg.values) return;
    const lines = fieldsIn(scopeOf(shown), msg.kind);
    // « street-address » et « address-line1 » ensemble : la première ligne une seule fois.
    const hasLine1 = lines.some((x) => x.f === 'address-line1');
    for (const { el, f } of lines) {
      if (f === 'cc-csc' || el.readOnly || el.disabled) continue;
      const value = f === 'street-address' && hasLine1 ? '' : valueFor(f, msg.values, el);
      if (value) put(el, value);
    }
  });

  // Envoi : ce qui a été saisi, pour la proposition d'enregistrement.
  function collect(scope) {
    for (const kind of ['card', 'address']) {
      const values = {};
      for (const { el, f } of fieldsIn(scope, kind)) {
        if (f === 'cc-csc' || !el.value) continue;
        const v = el.localName === 'select' ? (el.selectedOptions[0] ? el.selectedOptions[0].textContent.trim() : '') : el.value;
        if (f === 'cc-exp') { const m = v.match(/(\d{1,2})\s*[/\-. ]\s*(\d{2,4})/); if (m) { values['cc-exp-month'] = m[1]; values['cc-exp-year'] = m[2]; } continue; }
        if (f === 'cc-exp-month' && el.localName === 'select') { values[f] = el.value; continue; }
        values[f] = v.slice(0, 400);
      }
      if (Object.keys(values).length >= (kind === 'card' ? 1 : 3)) send({ type: 'submit', kind, values });
    }
  }
  addEventListener('submit', (e) => collect(e.target), true);
}

// Share Quote: tells Drift whether the page has selected text, so the sidebar can offer to copy it
// as a quote. Only when that changes, once the selection has settled: no message per keystroke.
function watchSelection() {
  let had = false;
  let timer = null;
  document.addEventListener('selectionchange', () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      const has = !!String(getSelection()).trim();
      if (has === had) return;
      had = has;
      try { ipcRenderer.send('orbe-quote', has); } catch {}
    }, 200);
  });
}

// Runs in the page's own world, before its scripts: Electron tells the main process nothing
// when a web notification is clicked, so every Notification the page builds gets a click
// listener. Only a real click counts (`isTrusted`: the page cannot fake one), and `clicked`
// lives in this closure alone. Functions are taken now, before the page can replace them.
function notificationHook(clicked) {
  const desc = Object.getOwnPropertyDescriptor(window, 'Notification');
  if (!desc || typeof desc.value !== 'function') return;
  const construct = Reflect.construct;
  const listen = EventTarget.prototype.addEventListener;
  const onClick = (e) => { if (e.isTrusted) clicked(); };
  desc.value = new Proxy(desc.value, {
    construct(target, args, newTarget) {
      const n = construct(target, args, newTarget);
      listen.call(n, 'click', onClick);
      return n;
    },
  });
  Object.defineProperty(window, 'Notification', desc);
}

// Exécuté dans le monde de la page : `document.cookie` vide et sans effet, pas de `cookieStore`.
function hideCookies() {
  Object.defineProperty(Document.prototype, 'cookie', { get: () => '', set: () => {}, configurable: false });
  try { delete window.cookieStore; Object.defineProperty(window, 'cookieStore', { value: undefined, configurable: false }); } catch {}
}

// Exécuté dans le monde de la page, avant ses scripts : bruit infime sur ce que lisent canvas,
// WebGL et audio, GPU générique, 8 cœurs. Les fonctions remplacées restent des Proxy des
// originales (toString natif, même nom, même nombre d'arguments).
function farble(seed) {
  const mix = (i) => { let x = (i ^ seed) >>> 0; x = Math.imul(x ^ (x >>> 16), 0x45d9f3b); x = Math.imul(x ^ (x >>> 16), 0x45d9f3b); return (x ^ (x >>> 16)) >>> 0; };
  // Un pixel sur ~50 (positions tirées de la graine) voit le bit de poids faible d'une couleur
  // basculer ; seuls ces pixels sont visités, une page qui lit son canvas à chaque image reste fluide.
  const noise = (data) => {
    for (let px = mix(0) % 50; px * 4 < data.length; px += 1 + (mix(px) % 99)) data[px * 4 + (mix(px + 1) % 3)] ^= 1;
    return data;
  };
  const wrap = (proto, name, make) => {
    const d = Object.getOwnPropertyDescriptor(proto, name);
    if (!d || typeof d.value !== 'function') return;
    Object.defineProperty(proto, name, { ...d, value: new Proxy(d.value, { apply: make(d.value) }) });
  };
  const C2D = CanvasRenderingContext2D.prototype;
  const realGet = C2D.getImageData;
  wrap(C2D, 'getImageData', (orig) => (fn, self, args) => { const img = Reflect.apply(orig, self, args); noise(img.data); return img; });
  // Export d'un canvas : copie bruitée sur un canvas à part, l'original reste intact.
  const noisyCopy = (canvas) => {
    if (!canvas.width || !canvas.height) return null;
    const copy = document.createElement('canvas');
    copy.width = canvas.width; copy.height = canvas.height;
    const cx = copy.getContext('2d');
    cx.drawImage(canvas, 0, 0);
    const img = Reflect.apply(realGet, cx, [0, 0, copy.width, copy.height]);
    noise(img.data);
    cx.putImageData(img, 0, 0);
    return copy;
  };
  const HC = HTMLCanvasElement.prototype;
  for (const name of ['toDataURL', 'toBlob']) {
    wrap(HC, name, (orig) => (fn, self, args) => { let c = null; try { c = noisyCopy(self); } catch {} return Reflect.apply(orig, c || self, args); });
  }
  // WebGL : nom du GPU générique, lecture des pixels bruitée.
  for (const G of [self.WebGLRenderingContext, self.WebGL2RenderingContext].filter(Boolean)) {
    wrap(G.prototype, 'getParameter', (orig) => (fn, self_, args) => {
      if (args[0] === 0x9245) return 'Google Inc. (Apple)'; // UNMASKED_VENDOR_WEBGL
      if (args[0] === 0x9246) return 'ANGLE (Apple, ANGLE Metal Renderer: Apple GPU, Unspecified Version)'; // UNMASKED_RENDERER_WEBGL
      return Reflect.apply(orig, self_, args);
    });
    wrap(G.prototype, 'readPixels', (orig) => (fn, self_, args) => { const out = Reflect.apply(orig, self_, args); const buf = args[6]; if (buf && buf.length) noise(buf); return out; });
  }
  // Audio : bruit de l'ordre de 1e-7, inaudible, qui change l'empreinte.
  const shake = (arr) => { for (let i = 0; i < arr.length; i += 1) if (mix(i) % 20 === 0) arr[i] += ((mix(i + 7) % 2) ? 1 : -1) * 1e-7; return arr; };
  if (self.AudioBuffer) wrap(AudioBuffer.prototype, 'getChannelData', (orig) => (fn, self_, args) => shake(Reflect.apply(orig, self_, args)));
  if (self.AnalyserNode) wrap(AnalyserNode.prototype, 'getFloatFrequencyData', (orig) => (fn, self_, args) => { const out = Reflect.apply(orig, self_, args); if (args[0]) shake(args[0]); return out; });
  // Matériel : la même valeur sur tous les Mac.
  try { Object.defineProperty(Navigator.prototype, 'hardwareConcurrency', { get: () => 8, configurable: true, enumerable: true }); } catch {}
}

function announceGpc() {
  Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { get: () => true, configurable: true, enumerable: true });
}

// Pages web seulement : ni l'interface d'Orbe, ni les extensions, ni about:blank.
if (typeof location !== 'undefined' && /^https?:$/.test(location.protocol)) {
  // The clicked notification's tab comes forward (src/main/permissions.js).
  if (process.isMainFrame) {
    try { contextBridge.executeInMainWorld({ func: notificationHook, args: [() => ipcRenderer.send(NOTIFY_CHANNEL)] }); } catch {}
  }
  start();
  startAutofill();
  // Cookies tiers bloqués : un cadre d'un autre site n'en voit aucun ; Global Privacy
  // Control annoncé à la page (src/main/privacy.js).
  let net = {};
  try { net = ipcRenderer.sendSync('orbe-3pc') || {}; } catch {}
  if (net.hide === true) try { contextBridge.executeInMainWorld({ func: hideCookies }); } catch {}
  if (net.gpc === true) try { contextBridge.executeInMainWorld({ func: announceGpc }); } catch {}
  if (Number.isInteger(net.fp) && net.fp > 0) try { contextBridge.executeInMainWorld({ func: farble, args: [net.fp] }); } catch {}
  // Main frame only: the quote is copied from it (window.js `copyQuote`).
  if (process.isMainFrame) watchSelection();
}
