/// How a list redraws when its model changes: in place, keeping every row's view, or rebuilt.
///
/// Library ▸ Downloads rebuilt its whole table on every progress report of a running download, many
/// times a second. Each rebuild took the rows' views out of the window, and with them the hovered row's
/// tip, whose 1.6 s wait started again every time: a running download's speed never showed on hover
/// (#1172). A change that keeps the same rows in the same order only refreshes what they show.
public enum ListRefresh {
    /// Whether `new` can be shown by refreshing the rows already on screen for `old`: the same rows, each
    /// named by a key, in the same order. A row with no key (one whose contents are a group that can
    /// change, such as a grid of media) always rebuilds the list.
    public static func inPlace(old: [String?], new: [String?]) -> Bool {
        guard !new.isEmpty, old.count == new.count else { return false }
        return zip(old, new).allSatisfy { a, b in a != nil && a == b }
    }

    /// A change a list can animate row by row: only new rows (`inserted`, indices in `new`) or only gone
    /// rows (`removed`, indices in `old`), every other row keeping its key and order. Anything else, a
    /// row without a key, a repeated key, or both kinds at once, is nil: the list rebuilds.
    public enum Edit: Equatable {
        case inserted([Int])
        case removed([Int])
    }

    public static func edit(old: [String?], new: [String?]) -> Edit? {
        guard !old.isEmpty, !new.isEmpty, old.count != new.count else { return nil }
        let o = old.compactMap { $0 }, n = new.compactMap { $0 }
        guard o.count == old.count, n.count == new.count,
              Set(o).count == o.count, Set(n).count == n.count else { return nil }
        let (long, short) = n.count > o.count ? (n, o) : (o, n)
        var picked: [Int] = []
        var j = 0
        for (i, k) in long.enumerated() {
            if j < short.count, short[j] == k { j += 1 } else { picked.append(i) }
        }
        guard j == short.count else { return nil }
        return n.count > o.count ? .inserted(picked) : .removed(picked)
    }
}
