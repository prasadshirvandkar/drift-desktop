import Foundation

/// Library ▸ Bookmarks: every space's favorites and pinned tabs, which are Drift's bookmarks as
/// they were Arc's (⌘D pins a tab), in one list, grouped by space and folder or by site.
public enum LibraryBookmarks {
    public enum Grouping: String, CaseIterable, Sendable {
        /// Each space, then its favorites, its pinned tabs and each folder in sidebar order.
        case space
        /// Each site, most bookmarked first.
        case site
    }

    /// A favorite or pinned tab, where it is in the sidebar.
    public struct Bookmark: Equatable, Sendable {
        /// The tab's sidebar item.
        public var id: UUID
        public var title: String
        public var url: String
        public var spaceID: UUID
        /// The folders it's in, outermost first; "Favorites" for a favorite.
        public var folders: [String]
        public init(id: UUID, title: String, url: String, spaceID: UUID, folders: [String]) {
            self.id = id; self.title = title; self.url = url; self.spaceID = spaceID; self.folders = folders
        }

        /// Its site's host without "www.", or "Other" for a page with none.
        public var site: String {
            guard let host = URL(string: url)?.host?.lowercased(), !host.isEmpty else { return "Other" }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    /// Bookmarks under one folder path of a group ([] for those at its top).
    public struct Section: Equatable, Sendable {
        public var folders: [String]
        public var bookmarks: [Bookmark]
        public init(folders: [String], bookmarks: [Bookmark]) { self.folders = folders; self.bookmarks = bookmarks }
    }

    /// A space (or a site) and its bookmarks.
    public struct Group: Equatable, Sendable {
        public var title: String
        /// The space's emoji or symbol, when grouped by space.
        public var emoji: String
        public var spaceID: UUID?
        public var sections: [Section]
        public init(title: String, emoji: String, spaceID: UUID?, sections: [Section]) {
            self.title = title; self.emoji = emoji; self.spaceID = spaceID; self.sections = sections
        }
        public var count: Int { sections.reduce(0) { $0 + $1.bookmarks.count } }
    }

    /// Every favorite and pinned tab of `spaces`, in their order and the sidebar's: favorites
    /// first, then pinned tabs and folders, a split's panes where the split is. Blank tabs aren't
    /// bookmarks. A pinned tab's address is its home (where Reset goes back to).
    public static func bookmarks(spaces: [Space], item: (UUID) -> SidebarItem?) -> [Bookmark] {
        var out: [Bookmark] = []
        func walk(_ id: UUID, space: UUID, folders: [String], depth: Int) {
            guard depth < 32, let container = item(id) else { return }
            for child in container.children {
                guard let it = item(child) else { continue }
                if let tab = it.tab {
                    guard !it.isEmptyTab else { continue }
                    let url = tab.savedURL.isEmpty ? tab.url : tab.savedURL
                    out.append(Bookmark(id: it.id, title: it.displayTitle, url: url, spaceID: space, folders: folders))
                } else if it.isSplit {
                    walk(it.id, space: space, folders: folders, depth: depth + 1)
                } else if it.isFolder {
                    walk(it.id, space: space, folders: folders + [it.displayTitle], depth: depth + 1)
                }
            }
        }
        for space in spaces where space.standaloneWindowID == nil {
            walk(space.favoritesContainerID, space: space.id, folders: ["Favorites"], depth: 0)
            walk(space.pinnedContainerID, space: space.id, folders: [], depth: 0)
        }
        return out
    }

    /// Whether `b` matches a search: its title, address or a folder it's in.
    public static func matches(_ b: Bookmark, query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let hay = ([b.title, b.url] + b.folders).joined(separator: " ").lowercased()
        return words.allSatisfy { hay.contains($0) }
    }

    /// The bookmarks that match `query` and are in `spacesShown` (empty: every space), grouped.
    public static func groups(_ bookmarks: [Bookmark], spaces: [Space], by grouping: Grouping, query: String = "",
                              spacesShown: Set<UUID> = []) -> [Group] {
        let shown = bookmarks.filter { (spacesShown.isEmpty || spacesShown.contains($0.spaceID)) && matches($0, query: query) }
        switch grouping {
        case .space:
            return spaces.compactMap { space in
                let mine = shown.filter { $0.spaceID == space.id }
                guard !mine.isEmpty else { return nil }
                var order: [[String]] = []
                var byPath: [[String]: [Bookmark]] = [:]
                for b in mine {
                    if byPath[b.folders] == nil { order.append(b.folders) }
                    byPath[b.folders, default: []].append(b)
                }
                // Favorites, then the pinned tabs outside folders, then the folders as they come.
                order.sort { rank($0) < rank($1) }
                return Group(title: space.title, emoji: space.symbol == nil ? space.emoji : "", spaceID: space.id,
                             sections: order.map { Section(folders: $0, bookmarks: byPath[$0]!) })
            }
        case .site:
            var bySite: [String: [Bookmark]] = [:]
            for b in shown { bySite[b.site, default: []].append(b) }
            return bySite.sorted { a, b in
                a.value.count != b.value.count ? a.value.count > b.value.count : a.key.localizedStandardCompare(b.key) == .orderedAscending
            }.map { site, list in
                Group(title: site, emoji: "", spaceID: nil, sections: [Section(folders: [], bookmarks: list)])
            }
        }
    }

    private static func rank(_ path: [String]) -> Int { path == ["Favorites"] ? 0 : path.isEmpty ? 1 : 2 }
}
