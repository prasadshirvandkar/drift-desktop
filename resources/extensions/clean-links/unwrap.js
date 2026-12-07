// A redirect page's address arrives after the # (rules.json sends it here before the request leaves).
// Its target parameter holds the real address: open that instead, without a step in history.
const KEYS = ["q", "url", "u", "to", "uddg"];
function target(raw) {
  let page;
  try { page = new URL(raw); } catch { return null; }
  for (const key of KEYS) {
    const value = page.searchParams.get(key);   // searchParams decodes %3A%2F%2F
    if (!value) continue;
    try {
      const url = new URL(value);
      if (url.protocol === "http:" || url.protocol === "https:") return url.href;
    } catch {}
  }
  return null;
}
const original = location.hash.slice(1);
const real = target(original);
if (real) {
  location.replace(real);
} else {
  // Nothing to unwrap after all: offer the page as it was (a click is a new request, so this rule
  // matches it again only if it had a target, which it hasn't).
  const note = document.getElementById("note");
  note.textContent = "This link couldn’t be unwrapped. ";
  const a = document.createElement("a");
  a.href = original; a.textContent = "Open it anyway";
  note.append(a);
}
