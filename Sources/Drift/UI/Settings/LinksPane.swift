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
                                  detail: "“Open Link in New Tab” shows the new tab. Off, the page you’re reading stays in front. ⇧⌘-click always switches.",
                                  isOn: $store.settings.openLinksInForeground)
            }
            // Its own section: it's about links from other apps, not new tabs. The count goes
            // beside the button instead of trailing the description.
            SettingsHeader("Links from other apps").padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow("Air Traffic Control",
                                 detail: "Send links from other apps to the space you choose, by what their address contains.") {
                    HStack(spacing: 8) {
                        if let count = routesCount { Text(count).font(.system(size: 12)).foregroundStyle(.secondary) }
                        Button("Edit Routes…") { showsAirTrafficControl = true }
                    }
                }
            }
        }
        .sheet(isPresented: $showsAirTrafficControl) {
            AirTrafficControlView().environment(store)
        }
    }

    private var routesCount: String? {
        switch store.settings.linkRoutes.count {
        case 0: return nil
        case 1: return "1 route"
        case let n: return "\(n) routes"
        }
    }
}
