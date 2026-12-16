import AppKit

/// File promises a drag left on the drag pasteboard. An NSFilePromiseProvider (what AppKit, WebKit and SwiftUI
/// drags write for a file to come) stays there after the drop and holds its delegate weakly. When Chromium posts
/// NSApplicationWillTerminateNotification as the last window goes, AppKit's own observer resolves every promise
/// Drift still owns; a provider whose delegate is gone has no file name to give, and -[NSPasteboardItem
/// setString:forType:] raises, so Drift ended in a crash report (crash-quit-file-promise). AppKit's observer runs
/// before anything Drift could add, so Drift drops them as it decides to quit.
enum DragPasteboardPromises {
    /// Written by every NSFilePromiseProvider.
    static let promiseID = NSPasteboard.PasteboardType("com.apple.pasteboard.NSFilePromiseID")

    /// Empties the drag pasteboard when it holds a file promise; true when it did.
    @discardableResult
    static func dropBeforeQuit(_ pasteboard: NSPasteboard = NSPasteboard(name: .drag)) -> Bool {
        guard pasteboard.types?.contains(promiseID) == true else { return false }
        pasteboard.clearContents()
        DriftLog.note("quit: dropped a file promise left on the drag pasteboard")
        return true
    }
}
