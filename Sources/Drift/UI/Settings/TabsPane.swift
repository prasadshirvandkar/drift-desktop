import SwiftUI

/// Tabs & Spaces: where new tabs go, Spaces, tab cleanup and sleeping, and Picture in Picture.
struct TabsPane: View {
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsSection(title: "Tabs") {
                SettingsItemRow("Add new tabs to the top", detail: "Otherwise they go to the bottom of Today.",
                                symbol: "plus.square.on.square", color: Color(nsColor: .systemBlue), isOn: $store.settings.newTabsAtTop)
                SettingsCardDivider()
                SettingsItemRow("Show the New Tab button above tabs", symbol: "plus", color: Color(nsColor: .systemBlue),
                                isOn: $store.settings.newTabButtonAtTop)
            }
            // Arc's single-space mode ("Hide Space Header" on the space's menu), for people who
            // don't use spaces; #154: Arc's favorites, one set per profile.
            SettingsSection(title: "Spaces") {
                SettingsItemRow("Show the space header with only one space",
                                detail: "Off hides the space’s name and icon at the bottom of the sidebar while you have one space.",
                                symbol: "square.on.square", color: Color(nsColor: .systemIndigo),
                                isOn: $store.settings.showSpaceHeaderOnSingleSpace)
                SettingsCardDivider()
                SettingsItemRow("Share Favorites across Spaces",
                                detail: "Spaces on one profile show the same Favorites. Off gives each Space its own copy.",
                                symbol: "star.fill", color: Color(nsColor: .systemYellow),
                                isOn: Binding(get: { store.settings.sharedFavorites }, set: { store.setFavoritesShared($0) }))
            }
            SettingsSection(title: "Cleanup", footnote: tabSleepNote) {
                SettingsItemRow(title: "Archive tabs I haven’t used", detail: "Unpinned tabs leave Today after this long.",
                                symbol: "archivebox.fill", color: Color(nsColor: .systemBrown)) {
                    HStack(spacing: 6) {
                        Picker("", selection: $store.settings.autoArchive) {
                            ForEach(AutoArchiveThreshold.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        .disabled(!store.settings.autoArchiveEnabled)
                        Toggle("Archive tabs I haven’t used", isOn: $store.settings.autoArchiveEnabled)
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }
                }
                SettingsCardDivider()
                // Tab sleeping (GitHub #153): 4 hours and nothing more unless you ask.
                SettingsItemRow(title: "Put tabs to sleep after", detail: "A sleeping tab frees its memory and reloads when you open it.",
                                symbol: "moon.zzz.fill", color: Color(nsColor: .systemPurple)) {
                    HStack(spacing: 6) {
                        Picker("", selection: $store.settings.tabSleepAfter) {
                            ForEach(TabSleepThreshold.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        .disabled(!store.settings.tabSleepTimerEnabled)
                        Toggle("Put tabs to sleep after", isOn: $store.settings.tabSleepTimerEnabled)
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }
                }
                SettingsCardDivider()
                SettingsItemRow("Put tabs to sleep when memory runs low", symbol: "memorychip.fill", color: Color(nsColor: .systemPurple),
                                isOn: $store.settings.tabSleepOnMemoryPressure)
            }
            SettingsSection(title: "Picture in Picture") {
                SettingsItemRow("Open Picture in Picture when you leave a video tab",
                                detail: "The video keeps playing in a small window on every desktop. ⇧⌘P opens it any time.",
                                symbol: "pip.fill", color: Color(nsColor: .systemTeal), isOn: $store.settings.autoPictureInPicture)
            }
        }
    }

    /// Says which tabs stay awake, before the user finds out.
    private var tabSleepNote: String {
        let s = store.settings
        let note = "Tabs playing sound, recording or holding text you typed never sleep."
        guard s.tabSleepTimerEnabled, TabSleepPolicy.timer(s.tabSleepAfter).keepsRecentTabs else { return note }
        return note + (s.tabSleepOnMemoryPressure ? " Nor do the 10 tabs you used last, unless memory runs low." : " Nor do the 10 tabs you used last.")
    }
}

/// Appearance: how the window looks around the page.
struct AppearancePane: View {
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsSection(title: "Window") {
                SettingsItemRow("Show the toolbar above the page", detail: "Back, forward, reload and the address, over every page.",
                                symbol: "menubar.rectangle", color: Color(nsColor: .systemBlue), isOn: $store.settings.showToolbar)
                SettingsCardDivider()
                SettingsItemRow("Pages fill the window edge to edge", detail: "No margin or rounded corners around the page.",
                                symbol: "rectangle.expand.vertical", color: Color(nsColor: .systemBlue), isOn: $store.settings.edgeToEdgeContent)
            }
            SettingsSection(title: "Sidebar") {
                SettingsItemRow("Preview a folder’s tabs when hovering over it", symbol: "folder.fill", color: Color(nsColor: .systemOrange),
                                isOn: $store.settings.folderPreviews)
                SettingsCardDivider()
                SettingsItemRow("Haptic feedback when reordering tabs", detail: "A light tap on the trackpad as tabs move past each other.",
                                symbol: "hand.tap.fill", color: Color(nsColor: .systemOrange), isOn: $store.settings.hapticFeedbackOnReorder)
            }
        }
    }
}

/// Links: where links open, from pages and from other apps.
struct LinksPane: View {
    @Environment(SidebarStore.self) private var store
    @State private var showsAirTrafficControl = false

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            // GitHub #183, Chrome's way and not Arc's: the page stays in front.
            SettingsSection(title: "Links in pages",
                            footnote: "“Open Link in Foreground Tab” and ⇧⌘-click still switch to the new tab.") {
                SettingsItemRow("Open links in new tabs in the background", detail: "The page you’re reading stays in front.",
                                symbol: "arrow.up.forward.square", color: Color(nsColor: .systemBlue), isOn: $store.settings.openLinksInBackground)
            }
            SettingsSection(title: "Links from other apps") {
                SettingsItemRow(title: "Air Traffic Control",
                                detail: "Choose which space links from other apps open in. \(routesSummary)",
                                symbol: "airplane", color: Color(nsColor: .systemGreen)) {
                    Button("Edit Routes…") { showsAirTrafficControl = true }
                }
            }
        }
        .sheet(isPresented: $showsAirTrafficControl) {
            AirTrafficControlView().environment(store)
        }
    }

    private var routesSummary: String {
        switch store.settings.linkRoutes.count {
        case 0: return "No routes yet."
        case 1: return "1 route."
        case let n: return "\(n) routes."
        }
    }
}
