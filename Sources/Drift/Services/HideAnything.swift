import AppKit
import DriftCEF

/// Edit ▸ Hide Anything (⇧⌘H), like Safari's "Hide Distracting Items": the page dims nothing, but
/// the box under the pointer is outlined, and a click makes it shrink, blur and fade away. Esc,
/// Done or ⇧⌘H again ends it; ⌘Z inside brings back the last one. What's hidden stays hidden on
/// that site (by CSS selector, per host, re-applied each time a page of it loads) until "Show All"
/// in the same pill. Incognito pages hide for now and remember nothing.
///
/// The picker runs in Drift's isolated world (PageScript), so the page can't see or stop it; its
/// Runtime.evaluate awaits a promise that settles when it ends, with what was hidden.
@MainActor
enum HideAnything {
    private static let key = "hiddenElementsBySite"
    private static let maxPerSite = 200
    /// Pages with the picker open (⇧⌘H again ends it there).
    private static var active = Set<ObjectIdentifier>()

    static func toggle(_ browser: DriftBrowser?, toast: @escaping (String) -> Void) {
        guard let b = browser, let host = host(of: b.currentURL) else { toast("Nothing to Hide Here"); return }
        let id = ObjectIdentifier(b)
        if active.contains(id) {
            b.evaluate(inIsolatedWorld: PageScript.world, params: params("window.__driftHide?.finish()", awaits: false)) { _, _ in }
            return
        }
        active.insert(id)
        let saved = b.isIncognito ? [] : selectors(for: host)
        let json = (try? String(data: JSONSerialization.data(withJSONObject: saved), encoding: .utf8)) ?? "[]"
        b.evaluate(inIsolatedWorld: PageScript.world, params: params("(\(picker))(\(json), \"\(accentCSS)\")", awaits: true)) { [weak b] result, _ in
            MainActor.assumeIsolated {
                active.remove(id)
                guard let b, !b.isIncognito, let value = value(result) as? [String: Any] else { return }
                let list = (value["hidden"] as? [String]) ?? []
                store(Array(list.suffix(maxPerSite)), for: host)
                let n = (value["added"] as? Int) ?? 0
                if value["reset"] as? Bool == true { toast("Showing Everything on \(host)") }
                else if n > 0 { toast(n == 1 ? "1 Item Hidden on \(host)" : "\(n) Items Hidden on \(host)") }
            }
        }
    }

    /// A page of a site with hidden items loaded: hide them again.
    static func apply(_ browser: DriftBrowser, url: String) {
        guard !browser.isIncognito, let host = host(of: url) else { return }
        let list = selectors(for: host)
        guard !list.isEmpty, let json = try? String(data: JSONSerialization.data(withJSONObject: list), encoding: .utf8) else { return }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: params("(\(applyJS))(\(json))", awaits: false)) { _, _ in }
    }

    static func host(of url: String) -> String? {
        guard let u = URL(string: url), ["http", "https"].contains(u.scheme ?? ""), var h = u.host?.lowercased() else { return nil }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    private static func selectors(for host: String) -> [String] {
        (UserDefaults.standard.dictionary(forKey: key)?[host] as? [String]) ?? []
    }

    private static func store(_ list: [String], for host: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        all[host] = list.isEmpty ? nil : list
        UserDefaults.standard.set(all, forKey: key)
    }

    private static func params(_ expression: String, awaits: Bool) -> String {
        let p: [String: Any] = ["expression": expression, "awaitPromise": awaits, "returnByValue": true]
        return String(data: (try? JSONSerialization.data(withJSONObject: p)) ?? Data(), encoding: .utf8) ?? "{}"
    }

    private static func value(_ result: String?) -> Any? {
        guard let r = result, let o = try? JSONSerialization.jsonObject(with: Data(r.utf8)) as? [String: Any] else { return nil }
        return (o["result"] as? [String: Any])?["value"]
    }

    /// Writes the site's rules into one style element (one rule each, so a selector the page no
    /// longer parses doesn't take the rest with it).
    private static let applyJS = #"""
    (list) => {
      let s = document.getElementById('__drift-hidden');
      if (!s) { s = document.createElement('style'); s.id = '__drift-hidden'; (document.head || document.documentElement).appendChild(s); }
      s.textContent = list.map(x => x + '{display:none!important}').join('\n');
    }
    """#

    /// The user's macOS accent colour as CSS, for the picker's outline, icon and Done button.
    static var accentCSS: String {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return String(format: "#%02x%02x%02x", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }

    private static let picker = #"""
    (saved, accent) => new Promise(resolve => {
      const H = window.__driftHide; if (H) { H.finish(); }
      const hidden = saved.slice(), undo = [];
      let added = 0, target = null, done = false;
      const apply = () => {
        let s = document.getElementById('__drift-hidden');
        if (!s) { s = document.createElement('style'); s.id = '__drift-hidden'; (document.head || document.documentElement).appendChild(s); }
        s.textContent = hidden.map(x => x + '{display:none!important}').join('\n');
      };
      const sel = el => {
        const parts = [];
        for (let e = el; e && e.nodeType === 1 && e !== document.documentElement && e !== document.body; e = e.parentElement) {
          if (e.id && !/\d{4,}|[:.]/.test(e.id) && document.querySelectorAll('#' + CSS.escape(e.id)).length === 1) { parts.unshift('#' + CSS.escape(e.id)); return parts.join(' > '); }
          let s = e.localName; const p = e.parentElement;
          if (p) { const same = [...p.children].filter(c => c.localName === e.localName); if (same.length > 1) s += ':nth-of-type(' + (same.indexOf(e) + 1) + ')'; }
          parts.unshift(s);
        }
        return 'body > ' + parts.join(' > ');
      };
      const host = document.createElement('div');
      host.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:none;all:initial;';
      host.style.position = 'fixed'; host.style.inset = '0'; host.style.zIndex = '2147483647'; host.style.pointerEvents = 'none'; host.style.setProperty('--a', accent);
      const root = host.attachShadow({ mode: 'closed' });
      root.innerHTML = `<style>
        :host { color-scheme: light dark; }
        .box { position: fixed; border-radius: 10px; border: 2px solid var(--a); background: color-mix(in srgb, var(--a) 12%, transparent);
          box-shadow: 0 0 0 4px color-mix(in srgb, var(--a) 15%, transparent); pointer-events: none; opacity: 0;
          transition: top .12s ease, left .12s ease, width .12s ease, height .12s ease, opacity .12s ease, transform .26s ease; }
        .pill { position: fixed; top: 14px; left: 50%; transform: translate(-50%, -8px); opacity: 0;
          display: flex; align-items: center; gap: 8px; padding: 6px 6px 6px 14px; border-radius: 999px;
          background: rgba(255,255,255,.96); color: #1d1d1f; box-shadow: 0 6px 24px rgba(0,0,0,.18), 0 0 0 .5px rgba(0,0,0,.12);
          font: 500 13px -apple-system, system-ui, sans-serif; pointer-events: auto; user-select: none;
          transition: transform .28s cubic-bezier(.2,.9,.3,1.2), opacity .2s ease; }
        .pill.in { transform: translate(-50%, 0); opacity: 1; }
        .pill svg { width: 16px; height: 16px; }
        .n { min-width: 18px; padding: 2px 8px; border-radius: 999px; background: rgba(0,0,0,.07); color: #6e6e73; text-align: center; font-variant-numeric: tabular-nums; }
        button { all: unset; cursor: default; padding: 4px 10px; border-radius: 999px; }
        button:hover { background: rgba(0,0,0,.07); }
        .done { background: var(--a); color: #fff; } .done:hover { background: color-mix(in srgb, var(--a) 85%, #000); }
        .pill svg { color: var(--a); }
        .reset[hidden] { display: none; }
        @media (prefers-color-scheme: dark) {
          .pill { background: rgba(44,44,46,.96); color: #f5f5f7; box-shadow: 0 6px 24px rgba(0,0,0,.5), 0 0 0 .5px rgba(255,255,255,.12); }
          .n, button:hover { background: rgba(255,255,255,.1); color: #c7c7cc; }
          .done:hover { background: color-mix(in srgb, var(--a) 85%, #fff); }
        }
      </style>
      <div class="box"></div>
      <div class="pill"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9.9 4.24A9 9 0 0 1 12 4c7 0 10 8 10 8a13.2 13.2 0 0 1-1.67 2.68M6.61 6.61A13.5 13.5 0 0 0 2 12s3 8 10 8a9.7 9.7 0 0 0 5.39-1.61M2 2l20 20M14.12 14.12a3 3 0 1 1-4.24-4.24"/></svg>
        <span>Hide anything</span><span class="n">0</span><button class="reset">Show All</button><button class="done">Done</button></div>`;
      const box = root.querySelector('.box'), pill = root.querySelector('.pill'), count = root.querySelector('.n'), reset = root.querySelector('.reset');
      const refresh = () => { count.textContent = hidden.length; reset.hidden = hidden.length === 0; };
      refresh();
      document.documentElement.appendChild(host);
      requestAnimationFrame(() => pill.classList.add('in'));
      const place = el => {
        target = el;
        if (!el) { box.style.opacity = '0'; return; }
        const r = el.getBoundingClientRect();
        Object.assign(box.style, { top: r.top - 3 + 'px', left: r.left - 3 + 'px', width: r.width + 'px', height: r.height + 'px', opacity: '1', transform: 'scale(1)' });
      };
      const ours = e => e.composedPath().includes(host);
      const pick = (x, y) => {
        let el = document.elementFromPoint(x, y);
        if (!el || el === host || el === document.documentElement || el === document.body) return null;
        // Skip slivers: a click on a thin wrapper means the box around it.
        while (el.parentElement && el.parentElement !== document.body) {
          const r = el.getBoundingClientRect(); if (r.width >= 24 && r.height >= 16) break; el = el.parentElement;
        }
        return el;
      };
      const move = e => { if (!ours(e)) place(pick(e.clientX, e.clientY)); };
      const block = e => { if (ours(e)) return; e.preventDefault(); e.stopImmediatePropagation(); };
      const click = e => {
        if (ours(e)) return;
        e.preventDefault(); e.stopImmediatePropagation();
        const el = target || pick(e.clientX, e.clientY); if (!el) return;
        const s = sel(el);
        box.style.transform = 'scale(.92)'; box.style.opacity = '0';
        const a = el.animate([{ opacity: 1, transform: 'scale(1)', filter: 'blur(0)' }, { opacity: 0, transform: 'scale(.9)', filter: 'blur(8px)' }],
          { duration: 280, easing: 'cubic-bezier(.4,0,.2,1)', fill: 'forwards' });
        a.finished.then(() => {
          if (!hidden.includes(s)) { hidden.push(s); added++; undo.push(s); }
          apply(); a.cancel(); refresh(); target = null;
        });
      };
      const key = e => {
        if (e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); finish(); }
        else if (e.key === 'z' && e.metaKey && undo.length) {
          e.preventDefault(); e.stopImmediatePropagation();
          const s = undo.pop(), i = hidden.indexOf(s); if (i >= 0) { hidden.splice(i, 1); added--; }
          apply(); refresh();
          for (const el of document.querySelectorAll(s)) el.animate([{ opacity: 0, transform: 'scale(.96)' }, { opacity: 1, transform: 'scale(1)' }], { duration: 220, easing: 'ease-out' });
        }
      };
      const evs = ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'auxclick', 'dblclick', 'contextmenu'];
      addEventListener('mousemove', move, true);
      addEventListener('click', click, true);
      evs.forEach(t => addEventListener(t, block, true));
      addEventListener('keydown', key, true);
      addEventListener('scroll', () => target && place(target), true);
      const prevCursor = document.documentElement.style.cursor;
      document.documentElement.style.cursor = 'crosshair';
      const finish = (wasReset) => {
        if (done) return; done = true;
        removeEventListener('mousemove', move, true); removeEventListener('click', click, true);
        evs.forEach(t => removeEventListener(t, block, true)); removeEventListener('keydown', key, true);
        document.documentElement.style.cursor = prevCursor;
        pill.classList.remove('in'); box.style.opacity = '0';
        setTimeout(() => host.remove(), 250);
        delete window.__driftHide;
        resolve({ hidden, added: Math.max(added, 0), reset: wasReset === true });
      };
      root.querySelector('.done').addEventListener('click', () => finish());
      reset.addEventListener('click', () => {
        const back = hidden.splice(0); undo.length = 0; added = 0; apply(); refresh();
        for (const s of back) try { for (const el of document.querySelectorAll(s)) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 250 }); } catch {}
        finish(true);
      });
      window.__driftHide = { finish };
    })
    """#
}
