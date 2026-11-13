import Foundation

/// Notes: one plain-text page kept in Drift, like textarea.org, opened as a tab at
/// https://notes.drift/ (⌥⌘N, the Library's Notes button, "notes" in the command bar). Drift serves
/// the page itself (DriftCEF's notes handler), so nothing goes to the network, and the text lives
/// in the data folder as notes.txt, not in a website's storage: clearing browsing data leaves it.
///
/// The page saves 0.4 s after typing stops and again when it is hidden or closed. Shown again
/// (another tab had it open, or a relaunch), it takes the saved text if it has no unsaved typing.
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
      :root { --bg: #fdf6e3; --ink: #3c4a4f; --caret: #2aa198; --select: rgba(42,161,152,.22); }
      @media (prefers-color-scheme: dark) {
        :root { --bg: #073642; --ink: #e2e8e6; --caret: #93e0c8; --select: rgba(147,224,200,.22); }
      }
      html, body { height: 100%; margin: 0; background: var(--bg); }
      textarea {
        box-sizing: border-box; display: block; width: 100%; height: 100%;
        margin: 0; padding: 22px 24px 40vh; border: 0; outline: 0; resize: none;
        background: var(--bg); color: var(--ink); caret-color: var(--caret);
        font: 15px/1.7 ui-monospace, "SF Mono", Menlo, monospace; tab-size: 4;
      }
      textarea::selection { background: var(--select); }
      textarea::placeholder { color: var(--ink); opacity: .35; }
    </style>
    </head>
    <body>
    <textarea id="notes" spellcheck="false" autofocus placeholder="Type anything. It stays here." aria-label="Notes">{{TEXT}}</textarea>
    <script>
    (function () {
      var token = "{{TOKEN}}", area = document.getElementById("notes");
      var saved = area.value, timer = 0;
      function headers() { return { "X-Drift-Notes": token, "Content-Type": "text/plain;charset=utf-8" }; }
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
      // Tab indents instead of leaving the page (undo still works: it is typed text).
      area.addEventListener("keydown", function (e) {
        if (e.key === "Tab" && !e.shiftKey && !e.metaKey && !e.ctrlKey && !e.altKey) {
          e.preventDefault(); document.execCommand("insertText", false, "\t");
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
      var end = area.value.length;
      area.setSelectionRange(end, end);
      area.focus();
    })();
    </script>
    </body>
    </html>
    """#
}
