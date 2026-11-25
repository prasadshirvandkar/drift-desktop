import Foundation

/// Arc's Tidy Tabs (Arc Max, `createUnpinnedTabGroups()`), done with the Mac's own Apple Intelligence
/// model instead of Arc's server. The divider's Tidy button sorts a space's loose Today tabs under
/// named group headers (Arc's `SidebarItemData.tabGroup`): the model only proposes names and members;
/// everything here decides what the sidebar does with that answer. Arc 1.171, 4 Nov 2026.
public enum TidyTabs {
    /// Tidy shows beside Clear once two tabs are loose: grouping by hand whenever there's something
    /// to group (Arc waited for six Today tabs, canAutoOrganizeTodayTabs).
    public static let minimumLooseTabs = 2
    /// A model answer can't hold a sidebar's worth of tabs: the on-device model reads ~4K tokens.
    public static let maximumTabs = 60
    static let maximumTitleLength = 80
    static let maximumNameLength = 32

    /// One loose Today tab as the model sees it: its place in the prompt is its id.
    public struct Tab: Equatable, Sendable {
        public var title: String
        public var host: String
        public init(title: String, host: String) {
            self.title = title
            self.host = host
        }
    }

    /// One group of the model's answer: tab ids from the prompt.
    public struct Proposal: Equatable, Sendable {
        public var name: String
        public var tabs: [Int]
        public init(name: String, tabs: [Int]) {
            self.name = name
            self.tabs = tabs
        }
    }

    /// What the sidebar does: new groups, in order, and tabs added to groups Today already has.
    public struct Plan: Equatable, Sendable {
        public var newGroups: [Proposal]
        /// Existing group index (as passed in) → tab ids joining it.
        public var joins: [Int: [Int]]
        public init(newGroups: [Proposal], joins: [Int: [Int]]) {
            self.newGroups = newGroups
            self.joins = joins
        }
        public var isEmpty: Bool { newGroups.isEmpty && joins.isEmpty }
    }

    /// Whether the divider offers Tidy: two tabs are loose, and a loose tab came in since the last
    /// run (`tidied`: Today's tabs then). Arc hid the button after a run, even one that grouped
    /// nothing, and a second click on that spot did nothing.
    public static func offers<ID: Hashable>(looseTabs: [ID], tidied: Set<ID>?) -> Bool {
        guard looseTabs.count >= minimumLooseTabs else { return false }
        guard let tidied else { return true }
        return looseTabs.contains { !tidied.contains($0) }
    }

    /// What a good group is, shared by Tidy and by naming a group (`namingInstructions`).
    public static let grouping = """
    Group tabs by the task or topic they serve: what each page is about and what the person is doing \
    with it, never just which website it is on. Tabs from one website stay apart unless their content \
    or purpose is clearly related. For example: Capital One Travel, Expedia and Tripadvisor pages \
    planning a vacation are "Travel"; Amazon, Walmart and Target pages comparing things to buy are \
    "Shopping"; flights, hotels, restaurants and activities for one San Diego vacation are "San Diego \
    Trip"; Google Maps, menus and reservation pages for dinner are "Dinner Plans"; Gmail, Google \
    Calendar and a video-call link for the same meeting are "Project Kickoff"; documentation, API \
    references and GitHub issues for one feature are "Feature Development"; articles and papers about \
    climate change are "Climate Research"; job listings, career pages and application materials are \
    "Job Search"; banking, credit-card and budgeting pages are "Monthly Budget"; recipes, groceries \
    and meal planning for one dinner are "Dinner Recipes"; news articles about one event take a short \
    name for that event. A name is one to three words in title case, with no emoji and no quotes, \
    and never only a website's name.
    """

    public static let instructions = """
    You sort a person's open browser tabs into groups, like tidying loose papers into labelled folders. \
    \(grouping) Make two to six groups and give each tab to at most one group; a group needs at least \
    two tabs, and a tab that fits no group stays out of all of them.
    """

    /// The same for a model with no structured answer (a provider's, by API key): it answers JSON.
    public static let jsonInstructions = instructions + """
     Answer with JSON only, nothing before or after it: {"groups": [{"name": "Travel", "tabs": [0, 2]}]}
    """

    /// A provider model's JSON answer as proposals; nil when there's none in it.
    public static func proposals(fromJSON text: String) -> [Proposal]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = json["groups"] as? [[String: Any]] else { return nil }
        return groups.compactMap { g in
            guard let name = g["name"] as? String else { return nil }
            let tabs = (g["tabs"] as? [Any] ?? []).compactMap { ($0 as? Int) ?? ($0 as? String).flatMap(Int.init) }
            return Proposal(name: name, tabs: tabs)
        }
    }

    /// Naming one group: the model answers with its name alone.
    public static let namingInstructions = """
    You name a group of a person's open browser tabs, like labelling a folder. \(grouping) \
    Answer with the name alone.
    """

    /// The tabs to name, as 'title (site)' lines.
    public static func namingPrompt(tabs: [Tab]) -> String {
        (["Name a group of these tabs:"] + tabs.prefix(12).map { t in
            let title = clip(t.title.isEmpty ? t.host : t.title, maximumTitleLength)
            return t.host.isEmpty ? "- \(title)" : "- \(title) (\(t.host))"
        }).joined(separator: "\n")
    }

    /// A model's name made fit for a header: its first line, quotes and a trailing full stop off,
    /// three words at most, capped; nil when nothing is left.
    public static func cleanName(_ answer: String) -> String? {
        let line = answer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        var name = line.trimmingCharacters(in: .whitespaces)
        if let colon = name.range(of: ":"), name.lowercased().hasPrefix("name") { name = String(name[colon.upperBound...]) }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’*`.").union(.whitespaces))
        let words = name.split(whereSeparator: \.isWhitespace).prefix(3)
        let out = clip(words.joined(separator: " "), maximumNameLength)
        return out.isEmpty ? nil : out
    }

    /// The request: Arc's "Here are my tabs, in the format 'id: title':", plus the site, and the
    /// groups Today already has so new tabs can join them (Arc does that on a second Tidy).
    public static func prompt(tabs: [Tab], existingGroups: [String]) -> String {
        var lines = ["Here are my tabs, as 'id: title (site)':"]
        for (i, t) in tabs.prefix(maximumTabs).enumerated() {
            let title = clip(t.title.isEmpty ? t.host : t.title, maximumTitleLength)
            lines.append(t.host.isEmpty ? "\(i): \(title)" : "\(i): \(title) (\(t.host))")
        }
        if !existingGroups.isEmpty {
            lines.append("")
            lines.append("I already have these groups; reuse a name exactly to add tabs to it: "
                         + existingGroups.map { "\"\($0)\"" }.joined(separator: ", ") + ".")
        }
        return lines.joined(separator: "\n")
    }

    /// The model's answer made safe: ids in range and used once (first group wins), names trimmed
    /// and capped, a name that matches an existing group (any case) adds to it, two new groups with
    /// one name merge, and a new group needs two tabs. New groups keep the order of their first tab.
    public static func plan(_ proposals: [Proposal], tabCount: Int, existingGroups: [String]) -> Plan {
        var used = Set<Int>()
        var joins: [Int: [Int]] = [:]
        var newGroups: [Proposal] = []
        let existing = existingGroups.map(key)
        for p in proposals {
            let name = clip(p.name.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)), maximumNameLength)
            guard !name.isEmpty else { continue }
            var ids: [Int] = []
            for id in p.tabs where id >= 0 && id < min(tabCount, maximumTabs) && !used.contains(id) {
                used.insert(id)
                ids.append(id)
            }
            guard !ids.isEmpty else { continue }
            if let e = existing.firstIndex(of: key(name)) {
                joins[e, default: []].append(contentsOf: ids)
            } else if let n = newGroups.firstIndex(where: { key($0.name) == key(name) }) {
                newGroups[n].tabs.append(contentsOf: ids)
            } else {
                newGroups.append(Proposal(name: name, tabs: ids))
            }
        }
        newGroups = newGroups.filter { $0.tabs.count >= 2 }.map { Proposal(name: $0.name, tabs: $0.tabs.sorted()) }
        newGroups.sort { ($0.tabs.first ?? 0) < ($1.tabs.first ?? 0) }
        return Plan(newGroups: newGroups, joins: joins.mapValues { $0.sorted() })
    }

    /// Today's top level after a tidy: loose tabs left over first, in their order (Arc keeps new
    /// tabs above the groups), then the groups Today had, then the new ones. `Item` is either a loose
    /// tab or a group; `isGroup` tells them apart.
    public static func order<ID: Hashable>(today: [ID], isGroup: (ID) -> Bool, grouped: Set<ID>, newGroups: [ID]) -> [ID] {
        let loose = today.filter { !isGroup($0) && !grouped.contains($0) }
        let groups = today.filter(isGroup)
        return loose + groups + newGroups
    }

    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    static func clip(_ s: String, _ n: Int) -> String {
        let one = s.split(whereSeparator: \.isNewline).joined(separator: " ")
        return one.count <= n ? one : String(one.prefix(n - 1)) + "…"
    }
}
