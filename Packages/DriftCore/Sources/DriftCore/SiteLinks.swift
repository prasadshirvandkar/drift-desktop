import Foundation

/// Links the app opens to github.com/prasadshirvandkar/drift-desktop, tagged with the button that opened them.
///
/// A tab Drift opens by itself sends no referrer, so the site's analytics (Phantom) counted
/// these visits as "Direct / None", the same as a typed address. `utm_source=drift-app` plus a
/// campaign that names the button lets the site's stats tell the "Drift updated!" card's
/// What's new from Help → Release Notes. The tag names the button and nothing else: nothing
/// about the person or the Mac goes in it. The site removes it from the address bar once the
/// page view is counted (drift-website `CampaignTagCleanup`).
public enum SiteLinks {
    public static let source = "drift-app"

    /// Drift's home: every link the app opens to it is one of these, so a move is one change here.
    public static let repository = "https://github.com/prasadshirvandkar/drift-desktop"
    public static let releaseNotes = repository + "/releases"
    public static let issues = repository + "/issues"
    public static let privacy = repository + "/blob/main/docs/privacy.md"
    public static let protectedMedia = repository + "/blob/main/docs/protected-media.md"

    /// The button a link was opened from: the `utm_campaign` value.
    public enum Origin: String, CaseIterable, Sendable {
        /// What's new on the "Drift updated!" card.
        case whatsNew = "whats-new"
        /// The Help menu's links.
        case helpMenu = "help-menu"
        /// "Learn more" on the site control center's protected-media card.
        case protectedMedia = "protected-media"
        /// "Learn more" under onboarding's sharing row and in Settings ▸ Privacy.
        case privacy
        /// "here" on the command bar's search-suggestions banner (#314).
        case commandBarNotice = "command-bar-notice"
        /// "What’s sent" on the sidebar's "Help improve Drift" card.
        case sharingCard = "sharing-card"
    }

    /// `url` as it is. Drift tagged links to its website with the button that opened them for its
    /// analytics; Drift's links go to its GitHub repository, and Drift tags nothing.
    public static func tagged(_ url: String, from origin: Origin) -> String { url }
}
