import Foundation

/// When pages out of sight rest (Chromium's freezing, voted by BrowserManager.freezeIdleTabs).
/// Plugged in it is Arc's: 30 minutes out of sight, never the 10 tabs used last. On battery, or in
/// Low Power Mode, pages rest sooner: 5 minutes, and only the 5 tabs used last are kept. Chat,
/// mail and calendar pages never rest, so messages and reminders keep arriving.
public enum TabFreezePolicy {
    public struct Power: Equatable, Sendable {
        public var onBattery: Bool
        public var lowPowerMode: Bool
        public init(onBattery: Bool, lowPowerMode: Bool) { self.onBattery = onBattery; self.lowPowerMode = lowPowerMode }
        public static let pluggedIn = Power(onBattery: false, lowPowerMode: false)
        public var saving: Bool { onBattery || lowPowerMode }
    }

    /// Arc's timeToFreezeTab.
    public static let pluggedInDelay: TimeInterval = 30 * 60
    public static let batteryDelay: TimeInterval = 5 * 60

    public static func delay(_ power: Power) -> TimeInterval { power.saving ? batteryDelay : pluggedInDelay }

    public static func protectedRecentTabs(_ power: Power) -> Int { power.saving ? 5 : TabSleepPolicy.protectedRecentTabs }

    /// Hosts whose pages stay connected: messages, mail, calendars.
    static let connectedHosts: Set<String> = [
        "mail.google.com", "calendar.google.com", "chat.google.com", "messages.google.com", "voice.google.com",
        "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft",
        "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft",
        "mail.yahoo.com", "app.fastmail.com", "mail.proton.me", "calendar.proton.me", "app.hey.com", "app.superhuman.com",
        "app.slack.com", "discord.com", "web.whatsapp.com", "www.messenger.com", "messenger.com", "web.telegram.org",
        "app.element.io", "chat.zulip.org", "app.zulip.com", "www.icloud.com", "app.missiveapp.com", "web.skype.com",
        "www.instagram.com", "calendar.notion.so",
    ]

    /// Whether a page at `url` keeps its connection while out of sight.
    public static func staysConnected(_ url: String) -> Bool {
        guard let comps = URLComponents(string: url), let host = comps.host?.lowercased() else { return false }
        if host == "www.instagram.com" { return comps.path.hasPrefix("/direct") }
        if host == "www.icloud.com" { return comps.path.hasPrefix("/mail") || comps.path.hasPrefix("/calendar") }
        if host == "discord.com" { return comps.path.hasPrefix("/channels") }
        if connectedHosts.contains(host) { return true }
        // A workspace's own Slack, Zulip or Mattermost address.
        return host.hasSuffix(".slack.com") || host.hasSuffix(".zulipchat.com") || host.hasSuffix(".cloud.mattermost.com")
    }
}
