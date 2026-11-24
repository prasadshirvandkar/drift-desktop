import Foundation

/// Arc's View ▸ Appearance ("Websites, Easels, and Notes will use:", in the command bar "Switch to
/// Light Mode" and the like): Automatic follows the Mac. Light and Dark turn the browser as well as
/// its pages, as Arc's do: its windows, menus, command bar and Auto space themes (#362).
public enum WebsiteAppearance: String, Codable, CaseIterable, Sendable {
    case automatic, light, dark

    /// The appearance the browser itself takes: true dark, false light, nil the Mac's.
    public var forcesDark: Bool? {
        switch self {
        case .automatic: nil
        case .light: false
        case .dark: true
        }
    }

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    /// What Chromium's colour mode takes: 0 the system's, 1 light, 2 dark.
    public var chromiumMode: Int {
        switch self {
        case .automatic: 0
        case .light: 1
        case .dark: 2
        }
    }
}


/// A site's own appearance (the Site Control Center's Appearance row), over View ▸ Appearance:
/// Automatic follows it, Light and Dark set what the site's pages see as the colour scheme
/// (`prefers-color-scheme`), and Force Dark also turns on Chromium's auto-dark, which darkens a
/// page that has no dark theme of its own (Chrome's "Auto Dark Mode for Web Contents").
public enum SiteAppearance: String, Codable, CaseIterable, Sendable {
    case automatic, light, dark, forceDark

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        case .forceDark: "Force Dark"
        }
    }

    /// What a page gets, sent over DevTools: `scheme` for Emulation.setEmulatedMedia's
    /// prefers-color-scheme ("" leaves it to Chromium's colour mode, View ▸ Appearance), and
    /// `autoDark` for Emulation.setAutoDarkModeOverride.
    public struct PageLook: Equatable, Sendable {
        public var scheme: String
        public var autoDark: Bool
        public init(scheme: String, autoDark: Bool) { (self.scheme, self.autoDark) = (scheme, autoDark) }
        /// No emulation: what Chromium does on its own.
        public static let native = PageLook(scheme: "", autoDark: false)
    }

    /// The look for a page on a site with `choice` (nil: none saved). Force Dark Websites
    /// (`forceDark`) darkens every page that isn't on a site of its own while websites are dark
    /// (View ▸ Appearance Dark, or Automatic on a dark Mac); a site set to Light keeps its own.
    public static func look(choice: SiteAppearance?, websites: WebsiteAppearance, forceDark: Bool, systemDark: Bool) -> PageLook {
        switch choice ?? .automatic {
        case .light: return PageLook(scheme: "light", autoDark: false)
        case .dark: return PageLook(scheme: "dark", autoDark: false)
        case .forceDark: return PageLook(scheme: "dark", autoDark: true)
        case .automatic:
            let dark = websites == .dark || (websites == .automatic && systemDark)
            return PageLook(scheme: "", autoDark: forceDark && dark)
        }
    }

    /// The key a site's choice is saved under: the registrable domain (a page on
    /// mail.example.com and one on example.com share it), else the host.
    public static func key(for url: String) -> String? {
        SiteKey.site(of: url) ?? URL(string: url)?.host?.lowercased()
    }
}
