import DriftCore
import Foundation
import Testing

/// Library ▸ Bookmarks: favorites and pinned tabs from every space, grouped.
struct LibraryBookmarksTests {
    final class Tree {
        var items: [UUID: SidebarItem] = [:]
        var spaces: [Space] = []

        @discardableResult
        func add(_ data: ItemData, title: String? = nil, under parent: UUID?) -> UUID {
            let id = UUID()
            items[id] = SidebarItem(id: id, parentID: parent, title: title, children: [], isUnread: false, createdAt: Date(), data: data)
            if let parent { items[parent]?.children.append(id) }
            return id
        }

        func tab(_ url: String, _ title: String, under parent: UUID) -> UUID {
            add(.tab(TabData(url: url, title: title)), title: title, under: parent)
        }

        func folder(_ title: String, under parent: UUID) -> UUID { add(.folder, title: title, under: parent) }

        func space(_ title: String, emoji: String) -> Space {
            let sid = UUID()
            let fav = add(.container(.favorites(spaceID: sid)), under: nil), pin = add(.container(.pinned(spaceID: sid)), under: nil)
            let today = add(.container(.today(spaceID: sid)), under: nil)
            let s = Space(id: sid, title: title, emoji: emoji, theme: SpaceTheme.presets[0], favoritesContainerID: fav,
                          pinnedContainerID: pin, todayContainerID: today, createdAt: Date())
            spaces.append(s)
            return s
        }

        var bookmarks: [LibraryBookmarks.Bookmark] { LibraryBookmarks.bookmarks(spaces: spaces, item: { self.items[$0] }) }
    }

    /// Two spaces: Work with a favorite, a pinned tab, a folder with a subfolder and a split; Home
    /// with one pinned tab; and Today tabs and a blank pinned tab that aren't bookmarks.
    static func sample() -> (Tree, Space, Space) {
        let t = Tree()
        let work = t.space("Work", emoji: "💼"), home = t.space("Home", emoji: "🏠")
        t.tab("https://mail.example.com", "Mail", under: work.favoritesContainerID)
        let docs = t.folder("Docs", under: work.pinnedContainerID)
        t.tab("https://www.github.com/drift", "Drift repo", under: docs)
        let deep = t.folder("Specs", under: docs)
        t.tab("https://github.com/drift/specs", "Specs", under: deep)
        t.tab("https://calendar.example.com", "Calendar", under: work.pinnedContainerID)
        let split = t.add(.split(SplitData()), under: work.pinnedContainerID)
        t.tab("https://github.com/issues", "Issues", under: split)
        t.tab("about:blank", "", under: work.pinnedContainerID)
        t.tab("https://news.example.com", "News", under: work.todayContainerID)
        t.tab("https://recipes.example.org", "Recipes", under: home.pinnedContainerID)
        return (t, work, home)
    }

    @Test func collectsFavoritesAndPinnedInSidebarOrder() {
        let (t, work, home) = Self.sample()
        let b = t.bookmarks
        #expect(b.map(\.title) == ["Mail", "Drift repo", "Specs", "Calendar", "Issues", "Recipes"])
        #expect(b.map(\.folders) == [["Favorites"], ["Docs"], ["Docs", "Specs"], [], [], []])
        #expect(b.prefix(5).allSatisfy { $0.spaceID == work.id } && b[5].spaceID == home.id)
    }

    @Test func pinnedTabsKeepTheirHome() {
        let t = Tree()
        let s = t.space("S", emoji: "")
        let id = t.tab("https://a.example/home", "A", under: s.pinnedContainerID)
        t.items[id]?.data = .tab({ var d = TabData(url: "https://a.example/home", title: "A"); d.url = "https://a.example/elsewhere"; return d }())
        #expect(t.bookmarks.first?.url == "https://a.example/home")
    }

    @Test func groupsBySpaceThenFolder() {
        let (t, work, home) = Self.sample()
        let g = LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .space)
        #expect(g.map(\.title) == ["Work", "Home"])
        #expect(g[0].emoji == "💼" && g[0].spaceID == work.id && g[1].spaceID == home.id)
        // Favorites, then pinned tabs outside folders, then folders as they come.
        #expect(g[0].sections.map(\.folders) == [["Favorites"], [], ["Docs"], ["Docs", "Specs"]])
        #expect(g[0].sections[1].bookmarks.map(\.title) == ["Calendar", "Issues"])
        #expect(g[0].count == 5)
    }

    @Test func groupsBySiteMostFirst() {
        let (t, _, _) = Self.sample()
        let g = LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .site)
        #expect(g.first?.title == "github.com")
        #expect(g.first?.count == 3)
        #expect(g.dropFirst().map(\.title) == ["calendar.example.com", "mail.example.com", "recipes.example.org"])
    }

    @Test func searchAndSpaceFilter() {
        let (t, work, home) = Self.sample()
        // A folder's name finds what's in it; every word must match.
        #expect(LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .space, query: "docs").first?.count == 2)
        #expect(LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .space, query: "github specs").first?.count == 1)
        #expect(LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .space, query: "nothing").isEmpty)
        let onlyHome = LibraryBookmarks.groups(t.bookmarks, spaces: t.spaces, by: .space, spacesShown: [home.id])
        #expect(onlyHome.map(\.title) == ["Home"])
        #expect(!onlyHome.contains { $0.spaceID == work.id })
    }

    @Test func blankWindowSpacesAreLeftOut() {
        let t = Tree()
        var s = t.space("Blank", emoji: "")
        s.standaloneWindowID = UUID()
        t.spaces = [s]
        t.tab("https://a.example", "A", under: s.pinnedContainerID)
        #expect(t.bookmarks.isEmpty)
    }

    @Test func sites() {
        func site(_ url: String) -> String { LibraryBookmarks.Bookmark(id: UUID(), title: "", url: url, spaceID: UUID(), folders: []).site }
        #expect(site("https://WWW.Example.com/x") == "example.com")
        #expect(site("drift://notes") == "notes")
        #expect(site("not a url") == "Other")
    }
}
