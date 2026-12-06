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
                                  detail: "Click the sidebar’s address to edit it in place. \(KeyBindingRegistry.shared.action("editURL")?.primary?.display ?? "⌘L") still opens the command bar.",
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
                        .disabled(store.settings.addressBarShowsGlass && Self.glassAvailable)
                })
                SettingsCardDivider()
                SettingsToggleRow("Liquid Glass address bar",
                                  detail: Self.glassAvailable
                                      ? "The address bar turns to Liquid Glass tinted with the space’s colour. Off keeps the standard panel."
                                      : "The address bar turns to Liquid Glass tinted with the space’s colour. Needs macOS 26 or later.",
                                  isOn: Binding(get: { store.settings.addressBarShowsGlass },
                                                set: { store.settings.addressBarGlass = $0 }),
                                  // The Liquid Glass sidebar brings the address bar's glass with it.
                                  enabled: Self.glassAvailable && !store.settings.liquidGlassSidebar)
                SettingsCardDivider()
                SettingsPlainRow("Group new tabs",
                                 detail: "Links you open in a new tab group with the page they came from. Tidy groups the rest. " + TabGroupModel.explanation,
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
                                  detail: "Pinned tabs show as icons in a grid, like Favorites.",
                                  isOn: $store.settings.pinnedTabsAsIcons)
                SettingsCardDivider()
                SettingsToggleRow("Horizontal tabs",
                                  detail: "Tabs run across the top of the window instead of down the sidebar.",
                                  isOn: $store.settings.horizontalTabs)
                SettingsCardDivider()
                SettingsPlainRow("Tab colour",
                                 detail: "The open tab and toolbar take the website’s colour.",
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
                                  detail: "A hidden sidebar leaves a strip of tab icons at the window’s edge.",
                                  isOn: $store.settings.sidebarIconRail)
                SettingsCardDivider()
                SettingsSwitchRow("New tabs at the top",
                                  detail: "A new tab goes above your other tabs instead of below them.",
                                  isOn: $store.settings.newTabsAtTop) { SettingsArt.newTabsAtTop }
                SettingsCardDivider()
                SettingsSwitchRow("New Tab button above tabs",
                                  detail: "The + New Tab row sits at the top of the tab list.",
                                  isOn: $store.settings.newTabButtonAtTop) { SettingsArt.newTabButtonAtTop }
                SettingsCardDivider()
                SettingsSwitchRow("Folder previews",
                                  detail: "Hover over a closed folder to see the tabs inside it.",
                                  isOn: $store.settings.folderPreviews) { SettingsArt.folderPreviews }
                SettingsCardDivider()
                // Arc's single-space mode ("Hide Space Header" on the space's menu), for people who
                // don't use spaces.
                SettingsSwitchRow("Space header with one space",
                                  detail: "Show the space’s name and icon even with only one space.",
                                  isOn: $store.settings.showSpaceHeaderOnSingleSpace) { SettingsArt.spaceHeader }
            }

            SettingsHeader("Pages").padding(.top, 20)
            SettingsFeatureCard {
                SettingsSwitchRow("Edge to edge",
                                  detail: "Pages fill the window, with no margin or rounded corners around them.",
                                  isOn: $store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdge }
                SettingsCardDivider()
                SettingsSwitchRow("Automatic Picture in Picture",
                                  detail: "A playing video pops out into a floating window when you switch tabs.",
                                  isOn: $store.settings.autoPictureInPicture) { SettingsArt.autoPictureInPicture }
            }

            SettingsHeader("Tabs and Favorites").padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow("Haptic feedback",
                                  detail: "The trackpad taps lightly when a swipe, snap or Tidy completes.",
                                  isOn: $store.settings.hapticFeedback)
                SettingsCardDivider()
                SettingsPlainRow("Haptic strength",
                                 detail: "How hard the trackpad taps.",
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
                                  detail: "The trackpad taps as a dragged tab enters a group or folder, and as it lands.",
                                  isOn: $store.settings.hapticFeedbackOnReorder,
                                  enabled: store.settings.hapticFeedback)
                SettingsCardDivider()
                SettingsToggleRow("Pinned tabs work like apps",
                                  detail: "Pinned tabs and Favorites show unread badges, keep their page and never sleep.",
                                  isOn: $store.settings.pinnedTabsAsApps)
                SettingsCardDivider()
                // #154: Arc's favorites, one set per profile.
                SettingsToggleRow("Share Favorites across Spaces",
                                  detail: "Spaces on the same profile share one set of Favorites.",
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
                                  detail: "Unused tabs free their memory and reload when you open them.",
                                  isOn: $store.settings.tabSleepTimerEnabled) {
                    SettingsInlinePicker(label: "After", selection: $store.settings.tabSleepAfter, enabled: store.settings.tabSleepTimerEnabled) {
                        ForEach(TabSleepThreshold.allCases) { Text($0.label).tag($0) }
                    }
                }
                SettingsCardDivider()
                SettingsToggleRow("Free memory when the Mac runs short",
                                  detail: "When memory runs low, the longest-hidden tabs free theirs first.",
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
