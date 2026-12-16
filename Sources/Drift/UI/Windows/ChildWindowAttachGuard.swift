import AppKit
import DriftCEF
import ObjectiveC

/// Every `addChildWindow(_:ordered:)` in the process runs inside an Objective-C @try. AppKit orders a parent's whole
/// group again on each attach, and on macOS 27.0 a sheet holding a remote view (an open or save panel) threw there:
/// opening the command bar, a tooltip or a panel over it quit Drift (crash-child-window-attach-exception, ported from
/// Cra 89f046400). A caught attach is logged; the child stays the parent's but off screen.
enum ChildWindowAttachGuard {
    private static var installed = false

    /// Installed once, before the first window attaches anything (applicationWillFinishLaunching).
    static func install() {
        guard !installed else { return }
        installed = true
        let sel = #selector(NSWindow.addChildWindow(_:ordered:))
        guard let method = class_getInstanceMethod(NSWindow.self, sel) else { return }
        let original = method_getImplementation(method)
        // The child is optional: other code in the process passes nil, and a non-optional parameter would crash on it.
        let block: @convention(block) (NSWindow, NSWindow?, Int) -> Void = { parent, child, place in
            if let thrown = DriftCallAttachChildWindow(original, parent, child, place) {
                NSLog("Drift window: AppKit threw attaching %@ to %@: %@", child.map { "\(type(of: $0))" } ?? "nil",
                      "\(type(of: parent))", thrown)
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}
