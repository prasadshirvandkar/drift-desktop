import SwiftUI

/// Arc's Links pane: what "Open Link in New Tab" does and the "Air Traffic Control…" button.
/// Drift has no Little Windows or Peek, so links from other apps open in a tab.
struct LinksPane: View {
    @Environment(SidebarStore.self) private var store
    @State private var showsAirTrafficControl = false

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsHeader("New tabs")
            SettingsFeatureCard {
                // Off as in Arc, whose "Open Link in New Tab" keeps the page in front (#276).
                SettingsToggleRow("Switch to links opened in new tabs",
                                  detail: "“Open Link in New Tab” brings the new tab to the front. Off, the page you’re reading stays in front, as in Arc. ⌘-click opens a link behind the page and ⇧⌘-click switches to it either way.",
                                  isOn: $store.settings.openLinksInForeground)
                SettingsCardDivider()
                SettingsPlainRow("Air Traffic Control", detail: routesDetail) {
                    Button("Edit Routes…") { showsAirTrafficControl = true }
                }
            }
        }
        .sheet(isPresented: $showsAirTrafficControl) {
            AirTrafficControlView().environment(store)
        }
    }

    private var routesDetail: String {
        let lead = "Send links from other apps to the space you choose, by what their address contains."
        switch store.settings.linkRoutes.count {
        case 0: return lead
        case 1: return lead + " 1 route set."
        case let n: return lead + " \(n) routes set."
        }
    }
}
