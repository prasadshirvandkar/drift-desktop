import Foundation

/// Notes: one plain-text page kept in Drift, like textarea.org, opened as a tab at
/// https://notes.drift/ (⌥⌘N, the Library's Notes button, "notes" in the command bar). Drift serves
/// the page itself (DriftCEF's notes handler), so nothing goes to the network, and the text lives
/// in the data folder as notes.txt, not in a website's storage: clearing browsing data leaves it.
///
/// The page saves 0.4 s after typing stops and again when it is hidden or closed. Shown again
/// (another tab had it open, or a relaunch), it takes the saved text if it has no unsaved typing.
///
/// Lists carry on by themselves: Return after "- ", "* ", "• ", "1. " or "- [ ] " starts the next
/// item (numbers count up), Return on an empty item ends the list, Tab and ⇧Tab indent and outdent
/// an item, and ⌘Return ticks a checkbox. The page's look (one of ten backgrounds or the
/// system's, the font, its size, full or narrow width, lists on or off) is set from the button in
/// its corner and kept in notes-settings.json beside notes.txt.
enum NotesPage {
    /// Where the text is kept: notes.txt in Drift's data folder (DRIFT_DATA_DIR's in a test copy).
    static var fileURL: URL { AppPaths.file("notes.txt") }

    /// "{{TEXT}}" and "{{TOKEN}}" are filled in by the handler for each load.
    static let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Notes</title>
    <link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Crect width='32' height='32' rx='8' fill='%23073642'/%3E%3Cpath d='M9 11h14M9 16h14M9 21h9' stroke='%2393e0c8' stroke-width='2.5' stroke-linecap='round'/%3E%3C/svg%3E">
    <meta name="color-scheme" content="light dark">
    <style>
      :root { --bg: #fdf6e3; --ink: #3c4a4f; --caret: #2aa198; --font: ui-monospace, "SF Mono", Menlo, monospace; --size: 15px; --measure: none; }
      @media (prefers-color-scheme: dark) {
        :root { --bg: #073642; --ink: #e2e8e6; --caret: #93e0c8; }
      }
      html, body { height: 100%; margin: 0; background: var(--bg); transition: background .2s ease; }
      textarea {
        box-sizing: border-box; display: block; width: 100%; max-width: var(--measure); height: 100%;
        margin: 0 auto; padding: 22px 24px 40vh; border: 0; outline: 0; resize: none;
        background: transparent; color: var(--ink); caret-color: var(--caret);
        font: var(--size)/1.7 var(--font); tab-size: 4; transition: color .2s ease;
      }
      textarea::selection { background: color-mix(in srgb, var(--caret) 28%, transparent); }
      textarea::placeholder { color: var(--ink); opacity: .35; }

      #look { position: fixed; right: 16px; bottom: 16px; width: 34px; height: 34px; border-radius: 17px;
        border: 0; padding: 0; cursor: pointer; color: var(--ink); opacity: .28;
        background: color-mix(in srgb, var(--ink) 10%, transparent); transition: opacity .15s ease; }
      #look:hover, #look[aria-expanded="true"] { opacity: .85; }
      #look svg { display: block; margin: auto; }
      #panel { position: fixed; right: 16px; bottom: 60px; width: 264px; padding: 14px; border-radius: 16px;
        font: 12px/1.3 -apple-system, system-ui, sans-serif; color: #e8eaed; background: rgba(32, 33, 36, .96);
        box-shadow: 0 12px 40px rgba(0,0,0,.35), 0 0 0 .5px rgba(255,255,255,.12);
        opacity: 0; transform: translateY(6px) scale(.98); transform-origin: bottom right; pointer-events: none;
        transition: opacity .14s ease, transform .18s cubic-bezier(.2,.9,.3,1.15); }
      #panel.open { opacity: 1; transform: none; pointer-events: auto; }
      #panel h2 { margin: 0 0 8px; font-size: 11px; font-weight: 600; letter-spacing: .02em; color: rgba(232,234,237,.55); }
      #panel section + section { margin-top: 14px; }
      .swatches { display: grid; grid-template-columns: repeat(6, 1fr); gap: 8px; }
      .swatch { width: 32px; height: 32px; border-radius: 16px; border: 0; padding: 0; cursor: pointer; position: relative;
        box-shadow: inset 0 0 0 1px rgba(255,255,255,.14); transition: transform .12s ease; }
      .swatch:hover { transform: scale(1.08); }
      .swatch[aria-pressed="true"]::after { content: ""; position: absolute; inset: -4px; border-radius: 20px; border: 2px solid #8ab4f8; }
      .swatch.auto { background: linear-gradient(135deg, #fdf6e3 50%, #073642 50%); }
      .seg { display: flex; gap: 2px; padding: 2px; border-radius: 9px; background: rgba(255,255,255,.08); }
      .seg button { flex: 1; border: 0; padding: 6px 0; border-radius: 7px; cursor: pointer; color: inherit;
        background: transparent; font: inherit; }
      .seg button[aria-pressed="true"] { background: rgba(255,255,255,.18); }
      label.row { display: flex; align-items: center; justify-content: space-between; cursor: pointer; }
      label.row input { accent-color: #8ab4f8; width: 15px; height: 15px; margin: 0; }
    </style>
    </head>
    <body>
    <textarea id="notes" spellcheck="false" autofocus placeholder="Type anything. It stays here." aria-label="Notes">{{TEXT}}</textarea>
    <button id="look" title="Notes look" aria-label="Notes look" aria-expanded="false" aria-controls="panel">
      <svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="8" cy="8" r="6.25"/><path d="M8 1.75a6.25 6.25 0 0 0 0 12.5z" fill="currentColor"/></svg>
    </button>
    <div id="panel" role="dialog" aria-label="Notes look">
      <section><h2>Background</h2><div class="swatches" id="swatches"></div></section>
      <section><h2>Font</h2><div class="seg" data-key="font">
        <button data-value="mono">Mono</button><button data-value="sans">Sans</button><button data-value="serif">Serif</button></div></section>
      <section><h2>Size</h2><div class="seg" data-key="size">
        <button data-value="13">S</button><button data-value="15">M</button><button data-value="17">L</button><button data-value="20">XL</button></div></section>
      <section><h2>Width</h2><div class="seg" data-key="width">
        <button data-value="full">Full</button><button data-value="narrow">Narrow</button></div></section>
      <section><label class="row">Continue lists on Return<input type="checkbox" id="lists"></label></section>
    </div>
    <script>
    (function () {
      var token = "{{TOKEN}}", area = document.getElementById("notes");
      var saved = area.value, timer = 0;
      function headers() { return { "X-Drift-Notes": token, "Content-Type": "text/plain;charset=utf-8" }; }

      // MARK: Look
      var colors = [
        { id: "teal", bg: "#073642", ink: "#e2e8e6", caret: "#93e0c8" },
        { id: "night", bg: "#121316", ink: "#e6e6e6", caret: "#8ab4f8" },
        { id: "graphite", bg: "#2b2d31", ink: "#e4e5e7", caret: "#c3c7ce" },
        { id: "navy", bg: "#14223b", ink: "#dfe7f5", caret: "#7fb0ff" },
        { id: "plum", bg: "#2a1e33", ink: "#ece2f2", caret: "#d6a8f0" },
        { id: "forest", bg: "#15261c", ink: "#dfeee3", caret: "#8fd6a5" },
        { id: "paper", bg: "#ffffff", ink: "#24292f", caret: "#0969da" },
        { id: "cream", bg: "#fdf6e3", ink: "#3c4a4f", caret: "#2aa198" },
        { id: "sky", bg: "#e9f2fc", ink: "#1f3550", caret: "#2f6fd6" },
        { id: "rose", bg: "#fbeef0", ink: "#4a2a31", caret: "#d0506b" }
      ];
      var fonts = { mono: 'ui-monospace, "SF Mono", Menlo, monospace', sans: '-apple-system, system-ui, sans-serif',
                    serif: '"New York", ui-serif, Georgia, serif' };
      var settings = Object.assign({ bg: "auto", font: "mono", size: "15", width: "full", lists: true }, {{SETTINGS}});

      function apply() {
        var root = document.documentElement.style, c = colors.find(function (c) { return c.id === settings.bg; });
        ["--bg", "--ink", "--caret"].forEach(function (k) { root.removeProperty(k); });
        if (c) { root.setProperty("--bg", c.bg); root.setProperty("--ink", c.ink); root.setProperty("--caret", c.caret); }
        root.setProperty("--font", fonts[settings.font] || fonts.mono);
        root.setProperty("--size", (parseInt(settings.size, 10) || 15) + "px");
        root.setProperty("--measure", settings.width === "narrow" ? "760px" : "none");
        document.querySelectorAll(".swatch").forEach(function (b) { b.setAttribute("aria-pressed", b.dataset.value === settings.bg); });
        document.querySelectorAll(".seg").forEach(function (seg) {
          seg.querySelectorAll("button").forEach(function (b) { b.setAttribute("aria-pressed", b.dataset.value === String(settings[seg.dataset.key])); });
        });
        document.getElementById("lists").checked = !!settings.lists;
      }
      function store() {
        apply();
        fetch("/settings", { method: "POST", headers: headers(), body: JSON.stringify(settings) }).catch(function () {});
      }
      var swatches = document.getElementById("swatches");
      [{ id: "auto", name: "Match the system" }].concat(colors).forEach(function (c) {
        var b = document.createElement("button");
        b.className = "swatch" + (c.id === "auto" ? " auto" : "");
        b.dataset.value = c.id;
        b.title = c.name || c.id.charAt(0).toUpperCase() + c.id.slice(1);
        if (c.bg) b.style.background = c.bg;
        b.addEventListener("click", function () { settings.bg = c.id; store(); });
        swatches.appendChild(b);
      });
      document.querySelectorAll(".seg").forEach(function (seg) {
        seg.addEventListener("click", function (e) {
          var b = e.target.closest("button"); if (!b) return;
          settings[seg.dataset.key] = b.dataset.value; store();
        });
      });
      document.getElementById("lists").addEventListener("change", function (e) { settings.lists = e.target.checked; store(); });
      var look = document.getElementById("look"), panel = document.getElementById("panel");
      function openPanel(open) {
        panel.classList.toggle("open", open);
        look.setAttribute("aria-expanded", open);
        if (!open) area.focus();
      }
      look.addEventListener("click", function () { openPanel(!panel.classList.contains("open")); });
      document.addEventListener("mousedown", function (e) {
        if (panel.classList.contains("open") && !panel.contains(e.target) && !look.contains(e.target)) openPanel(false);
      });
      document.addEventListener("keydown", function (e) { if (e.key === "Escape" && panel.classList.contains("open")) openPanel(false); });
      apply();

      // MARK: Saving
      function save(keepalive) {
        clearTimeout(timer); timer = 0;
        var text = area.value;
        if (text === saved) return;
        fetch("/save", { method: "POST", headers: headers(), body: text, keepalive: !!keepalive })
          .then(function (r) { if (r.ok) saved = text; })
          .catch(function () {});
        if (keepalive) saved = text;
      }
      area.addEventListener("input", function () { clearTimeout(timer); timer = setTimeout(save, 400); });

      // MARK: Lists
      // Typed through insertText so ⌘Z undoes each step like typing.
      function replace(start, end, text) { area.setSelectionRange(start, end); document.execCommand("insertText", false, text); }
      function lineAt(pos) {
        var v = area.value, start = v.lastIndexOf("\n", pos - 1) + 1, end = v.indexOf("\n", pos);
        if (end < 0) end = v.length;
        return { start: start, end: end, text: v.slice(start, end) };
      }
      // The item's marker: "  - [ ] ", "• ", "3. "… and what the next item starts with.
      function marker(text) {
        var m;
        if ((m = /^(\s*)([-*•]) \[[ xX]\] /.exec(text))) return { prefix: m[0], next: m[1] + m[2] + " [ ] " };
        if ((m = /^(\s*)([-*•]) /.exec(text))) return { prefix: m[0], next: m[0] };
        if ((m = /^(\s*)(\d+)([.)]) /.exec(text))) return { prefix: m[0], next: m[1] + (parseInt(m[2], 10) + 1) + m[3] + " " };
        return null;
      }
      area.addEventListener("keydown", function (e) {
        if (e.isComposing) return;
        var s = area.selectionStart, end = area.selectionEnd, line = lineAt(s), mk = settings.lists ? marker(line.text) : null;
        if (e.key === "Enter" && e.metaKey && !e.shiftKey && !e.altKey && !e.ctrlKey) {
          var box = /^(\s*[-*•] \[)([ xX])\]/.exec(line.text);
          if (box) {
            e.preventDefault();
            var at = line.start + box[1].length;
            replace(at, at + 1, box[2] === " " ? "x" : " ");
            area.setSelectionRange(s, end);
          }
          return;
        }
        if (e.key === "Enter" && !e.metaKey && !e.shiftKey && !e.altKey && !e.ctrlKey && mk && s === end && s >= line.start + mk.prefix.length) {
          e.preventDefault();
          if (line.text.trim() === mk.prefix.trim()) {
            // An empty item ends the list. Chrome leaves the caret before the line's start after
            // deleting all of it, so it is put back there.
            area.setSelectionRange(line.start, line.end);
            document.execCommand("delete");
            area.setSelectionRange(line.start, line.start);
          } else {
            replace(s, s, "\n" + mk.next);
          }
          return;
        }
        if (e.key === "Tab" && !e.metaKey && !e.ctrlKey && !e.altKey) {
          e.preventDefault();
          if (mk && s === end) {
            if (e.shiftKey) {
              var lead = /^( {1,2}|\t)/.exec(line.text);
              if (lead) { replace(line.start, line.start + lead[0].length, ""); area.setSelectionRange(s - lead[0].length, s - lead[0].length); }
            } else {
              replace(line.start, line.start, "  "); area.setSelectionRange(s + 2, s + 2);
            }
          } else if (!e.shiftKey) {
            document.execCommand("insertText", false, "\t");
          }
        }
      });

      // Shown again: take the saved text when this page has no unsaved typing (another tab saved).
      function refresh() {
        if (timer || area.value !== saved) return;
        fetch("/text", { headers: headers() }).then(function (r) { return r.ok ? r.text() : null; }).then(function (text) {
          if (text === null || timer || area.value !== saved || text === saved) return;
          var start = area.selectionStart, end = area.selectionEnd;
          area.value = saved = text;
          area.setSelectionRange(Math.min(start, text.length), Math.min(end, text.length));
        }).catch(function () {});
      }
      document.addEventListener("visibilitychange", function () { document.hidden ? save(true) : refresh(); });
      window.addEventListener("focus", refresh);
      window.addEventListener("pagehide", function () { save(true); });
      var last = area.value.length;
      area.setSelectionRange(last, last);
      area.focus();
    })();
    </script>
    </body>
    </html>
    """#
}
