import Foundation

/// Settings ▸ Tabs ▸ "Tab colour": where the open tab and its toolbar take their colour from.
/// - `page`: the colour the page paints along its top edge (Amazon's orange bar, GitHub's
///   near-black header), as Dia does; a page with nothing opaque up there gives its theme-color.
/// - `themeColor`: only the page's `<meta name="theme-color">` (Arc's rule, Drift's before).
/// - `off`: no site's colour: the plain bar.
public enum SiteColorSource: String, Codable, CaseIterable, Sendable {
    case page, themeColor, off
}

public enum SiteColor {
    /// The tab's colour as "#RRGGBB", or "" for none (Drift's plain bar). `themeColor` is what
    /// the page declared, `pageColor` what was read off its top edge; either may be "" or
    /// malformed, which counts as unknown.
    public static func pick(_ source: SiteColorSource, themeColor: String, pageColor: String) -> String {
        let valid = { (hex: String) in isHex(hex) ? hex : nil }
        switch source {
        case .page: return valid(pageColor) ?? valid(themeColor) ?? ""
        case .themeColor: return valid(themeColor) ?? ""
        case .off: return ""
        }
    }

    /// "#RGB" or "#RRGGBB"; "", "none" and the rest are unknown. Its own check, not HexColor's,
    /// so the browser-manager harness builds it alone.
    static func isHex(_ s: String) -> Bool {
        guard s.first == "#", s.count == 4 || s.count == 7 else { return false }
        return s.dropFirst().allSatisfy(\.isHexDigit)
    }

    /// Run in the page (Drift's isolated world): the colour along the top edge, as "#rrggbb",
    /// or "" when nothing opaque is there. Three points across the top (10 %, 50 %, 90 %): each
    /// the first opaque background from the element there up through its parents; the colour
    /// most of them agree on, else the middle's. A half-transparent colour doesn't count.
    public static let topEdgeProbe = """
    (() => {
      const hex = c => {
        const m = c.match(/rgba?\\(\\s*([\\d.]+)[ ,]+([\\d.]+)[ ,]+([\\d.]+)(?:[ ,/]+([\\d.]+%?))?/);
        if (!m) return null;
        const a = m[4] === undefined ? 1 : (m[4].endsWith('%') ? parseFloat(m[4]) / 100 : +m[4]);
        if (a < 0.9) return null;
        return '#' + [m[1], m[2], m[3]].map(x => Math.round(+x).toString(16).padStart(2, '0')).join('');
      };
      const at = x => {
        for (let e = document.elementFromPoint(x, 1); e; e = e.parentElement) {
          const c = hex(getComputedStyle(e).backgroundColor);
          if (c) return c;
        }
        return null;
      };
      const w = innerWidth;
      if (!w || !document.documentElement) return '';
      const seen = [0.1, 0.5, 0.9].map(f => at(Math.floor(w * f)));
      const counts = {};
      for (const c of seen) if (c) counts[c] = (counts[c] || 0) + 1;
      const best = Object.keys(counts).find(c => counts[c] >= 2);
      return best || seen[1] || seen[0] || seen[2] || '';
    })()
    """
}
