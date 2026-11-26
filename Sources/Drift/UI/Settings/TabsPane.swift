import DriftCore
import SwiftUI

/// Settings ▸ Tabs. Dia draws this pane as a two-column form of checkboxes, whose titles didn't
/// say what each one did. Drift gives every setting a line saying what it changes, and the ones
/// that change how Drift looks a picture of it, the way Arc's Max pane draws a feature. The address
/// bar picks between onboarding's two layout pictures. Links have a pane of their own, as in Arc.
struct TabsPane: View {
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            // #305: onboarding's "Choose where the address bar goes". Arc keeps it in View ▸ Show Toolbar.
            SettingsHeader("Address bar")
            SettingsFeatureCard {
                HStack(spacing: 12) {
                    ForEach(AddressBarPlacement.allCases, id: \.self) { placement in
                        AddressBarTile(placement: placement, selection: $store.settings.addressBarPlacement)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
            }
            SettingsFootnote("\(KeyBindingRegistry.shared.action("toggleToolbar")?.primary?.display ?? "⇧⌘D") in any window, or the View menu’s Show Toolbar, switches it too.")
            SettingsFeatureCard {
                // GitHub #344, not in Arc: Arc's sidebar address opens the command bar on a click.
                SettingsToggleRow("Edit the address in the sidebar",
                                  detail: "Clicking the address at the top of the sidebar lets you edit it right there instead of opening the command bar. \(KeyBindingRegistry.shared.action("editURL")?.primary?.display ?? "⌘L") still opens the command bar.",
                                  isOn: $store.settings.editAddressInPlace,
                                  enabled: store.settings.addressBarPlacement == .sidebar)
            }
            .padding(.top, 12)

            // Settings that change how Drift looks carry a picture of the change.
            SettingsHeader("Sidebar").padding(.top, 20)
            SettingsFeatureCard {
                // Drift's own: macOS 26's Liquid Glass, tinted with the space's colour.
                SettingsToggleRow("Liquid Glass sidebar",
                                  detail: Self.glassAvailable
                                      ? "The sidebar and the frame round the page turn to translucent glass tinted with the space’s colour, the desktop showing through."
                                      : "The sidebar and the frame round the page turn to translucent glass tinted with the space’s colour. Needs macOS 26 or later.",
                                  isOn: $store.settings.liquidGlassSidebar,
                                  enabled: Self.glassAvailable)
                SettingsCardDivider()
                SettingsPlainRow("Address bar tint",
                                 detail: "How much of the space’s colour the address bar takes, from a neutral panel to the space’s own.",
                                 trailing: {
                    Slider(value: $store.settings.addressBarTint, in: 0...1)
                        .frame(width: 160)
                        .labelsHidden()
                })
                SettingsCardDivider()
                SettingsPlainRow("Address bar transparency",
                                 detail: "How much of the page shows through the address bar.",
                                 trailing: {
                    Slider(value: $store.settings.addressBarTransparency, in: 0...0.4)
                        .frame(width: 160)
                        .labelsHidden()
                        .disabled(store.settings.addressBarGlass && Self.glassAvailable)
                })
                SettingsCardDivider()
                SettingsToggleRow("Liquid Glass address bar",
                                  detail: Self.glassAvailable
                                      ? "The address bar turns to Liquid Glass tinted with the space’s colour. Off keeps the standard panel."
                                      : "The address bar turns to Liquid Glass tinted with the space’s colour. Needs macOS 26 or later.",
                                  isOn: $store.settings.addressBarGlass,
                                  enabled: Self.glassAvailable)
                SettingsCardDivider()
                SettingsPlainRow("Group new tabs",
                                 detail: "A link you open in a new tab (Open Link in New Tab, or ⌘-click) groups with the page it came from, named for what they’re about. Tabs are never grouped just because they share a website. Tidy, beside Clear, groups the rest by hand. " + TabGroupModel.explanation,
                                 trailing: {
                    Picker("Group new tabs", selection: $store.settings.autoGroupTabs) {
                        Text("Links opened from a page").tag(TabAutoGroup.Mode.links)
                        Divider()
                        Text("Off").tag(TabAutoGroup.Mode.off)
                    }
                    .labelsHidden()
                    .fixedSize()
                })
                SettingsCardDivider()
                SettingsToggleRow("Pinned tabs as icons",
                                  detail: "Pinned tabs show only their icons, in a grid like Favorites, so more of them fit. Hover over one for its name.",
                                  isOn: $store.settings.pinnedTabsAsIcons)
                SettingsCardDivider()
                SettingsToggleRow("Horizontal tabs",
                                  detail: "Your tabs run in a strip across the top of the window instead of down the sidebar, and the address goes in the toolbar above the page.",
                                  isOn: $store.settings.horizontalTabs)
                SettingsCardDivider()
                SettingsPlainRow("Tab colour",
                                 detail: "The open tab and the toolbar take the website’s colour. Match the page reads the colour along the top of the page; Theme colour uses the one the site declares.",
                                 trailing: {
                    Picker("Tab colour", selection: $store.settings.siteColorSource) {
                        Text("Match the page").tag(SiteColorSource.page)
                        Text("Theme colour").tag(SiteColorSource.themeColor)
                        Divider()
                        Text("Off").tag(SiteColorSource.off)
                    }
                    .labelsHidden()
                    .fixedSize()
                })
                SettingsCardDivider()
                SettingsToggleRow("Show tab icons when the sidebar is hidden",
                                  detail: "Hiding the sidebar leaves a narrow strip of your tabs’ icons at the window’s edge. Click one to open it, or the button at the top to bring the sidebar back.",
                                  isOn: $store.settings.sidebarIconRail)
                SettingsCardDivider()
                SettingsSwitchRow("New tabs at the top",
                                  detail: "A new tab goes above your other tabs instead of below them.",
                                  isOn: $store.settings.newTabsAtTop) { SettingsArt.newTabsAtTop }
                SettingsCardDivider()
                SettingsSwitchRow("New Tab button above tabs",
                                  detail: "The + New Tab row sits at the top of the tab list, where you can always reach it.",
                                  isOn: $store.settings.newTabButtonAtTop) { SettingsArt.newTabButtonAtTop }
                SettingsCardDivider()
                SettingsSwitchRow("Folder previews",
                                  detail: "Hover over a closed folder to see the tabs inside it.",
                                  isOn: $store.settings.folderPreviews) { SettingsArt.folderPreviews }
                SettingsCardDivider()
                // Arc's single-space mode ("Hide Space Header" on the space's menu), for people who
                // don't use spaces.
                SettingsSwitchRow("Space header with one space",
                                  detail: "Show the space’s name at the top and its icon at the bottom of the sidebar, even while you have only one space.",
                                  isOn: $store.settings.showSpaceHeaderOnSingleSpace) { SettingsArt.spaceHeader }
            }

            SettingsHeader("Pages").padding(.top, 20)
            SettingsFeatureCard {
                SettingsSwitchRow("Edge to edge",
                                  detail: "Pages fill the window, with no margin or rounded corners around them.",
                                  isOn: $store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdge }
                SettingsCardDivider()
                SettingsSwitchRow("Automatic Picture in Picture",
                                  detail: "Switch away from a tab playing a video and the video keeps playing in a small floating window. A site you set in its site controls keeps its own choice.",
                                  isOn: $store.settings.autoPictureInPicture) { SettingsArt.autoPictureInPicture }
            }

            SettingsHeader("Tabs and Favorites").padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow("Haptic feedback",
                                  detail: "A Force Touch trackpad taps lightly when a swipe goes back or forward, the sidebar or a split snaps into place, and Tidy groups your tabs. Not while you scroll, type or switch tabs.",
                                  isOn: $store.settings.hapticFeedback)
                SettingsCardDivider()
                SettingsPlainRow("Haptic strength",
                                 detail: "How hard the trackpad taps. Stronger than macOS’s own haptics, which are faint.",
                                 trailing: {
                    Picker("Haptic strength", selection: $store.settings.hapticStrength) {
                        Text("Light").tag(HapticStrength.light)
                        Text("Medium").tag(HapticStrength.medium)
                        Text("Strong").tag(HapticStrength.strong)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!store.settings.hapticFeedback)
                })
                SettingsCardDivider()
                SettingsToggleRow("Haptic feedback when reordering",
                                  detail: "The trackpad taps as a dragged tab moves into a group, Pinned or a folder, and as it lands.",
                                  isOn: $store.settings.hapticFeedbackOnReorder,
                                  enabled: store.settings.hapticFeedback)
                SettingsCardDivider()
                SettingsToggleRow("Pinned tabs work like apps",
                                  detail: "Pinned tabs and Favorites show unread counts as a badge, open links to other sites in a new tab so they stay on their own page, and never sleep.",
                                  isOn: $store.settings.pinnedTabsAsApps)
                SettingsCardDivider()
                // #154: Arc's favorites, one set per profile.
                SettingsToggleRow("Share Favorites across Spaces",
                                  detail: "Spaces on the same profile show the same Favorites, as in Arc. Turning it on combines their Favorites; turning it off gives each Space its own copy.",
                                  isOn: Binding(get: { store.settings.sharedFavorites }, set: { store.setFavoritesShared($0) }))
            }

            SettingsHeader("Tab cleanup").padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow("Archive unused tabs",
                                  detail: "Today tabs you haven’t opened for a while move to the archive. Pinned tabs and Favorites stay.",
                                  isOn: $store.settings.autoArchiveEnabled) {
                    SettingsInlinePicker(label: "After", selection: $store.settings.autoArchive, enabled: store.settings.autoArchiveEnabled) {
                        ForEach(AutoArchiveThreshold.allCases) { Text($0.label).tag($0) }
                    }
                }
                SettingsCardDivider()
                // Tab sleeping (GitHub #153): Arc's 4 hours and nothing more unless you ask.
                SettingsToggleRow("Free memory from unused tabs",
                                  detail: "A tab you haven’t used for a while is forced out of memory and reloads when you open it.",
                                  isOn: $store.settings.tabSleepTimerEnabled) {
                    SettingsInlinePicker(label: "After", selection: $store.settings.tabSleepAfter, enabled: store.settings.tabSleepTimerEnabled) {
                        ForEach(TabSleepThreshold.allCases) { Text($0.label).tag($0) }
                    }
                }
                SettingsCardDivider()
                SettingsToggleRow("Free memory when the Mac runs short",
                                  detail: "While macOS is short of memory, the tabs hidden longest are forced out of it, a few at a time.",
                                  isOn: $store.settings.tabSleepOnMemoryPressure)
            }
            SettingsFootnote(tabSleepNote)
        }
    }

    private static var glassAvailable: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// Says which tabs stay in memory, before the user finds out.
    private var tabSleepNote: String {
        let s = store.settings
        let note = "Tabs playing sound, recording or holding text you typed stay in memory."
        guard s.tabSleepTimerEnabled, TabSleepPolicy.timer(s.tabSleepAfter).keepsRecentTabs else { return note }
        return note + (s.tabSleepOnMemoryPressure ? " So do the 10 tabs you used last, unless the Mac is short of memory." : " So do the 10 tabs you used last.")
    }
}

/// One of the two address bar layouts: onboarding's picture (Dia's TabLayout artwork) with a
/// ring when picked, its name and where that puts the address bar underneath.
private struct AddressBarTile: View {
    let placement: AddressBarPlacement
    @Binding var selection: AddressBarPlacement
    @Environment(\.colorScheme) private var scheme

    private static let width: CGFloat = 150

    var body: some View {
        let selected = selection == placement
        let k = Self.width / 230
        VStack(spacing: 4) {
            LayoutArt(toolbar: placement == .toolbar, selected: selected, dark: scheme == .dark)
                .frame(width: 230, height: 180)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: 230 * k, height: 180 * k, alignment: .topLeading)
            Text(placement.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
            Text(placement.detail).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selection = placement } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(placement.title): the address bar \(placement.detail.lowercased())")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = placement }
    }
}
