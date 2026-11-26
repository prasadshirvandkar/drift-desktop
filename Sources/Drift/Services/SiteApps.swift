import AppKit
import DriftCEF
import DriftCore

/// File ▸ Install Site as App…: the page's site as an app of its own in ~/Applications/Drift Apps,
/// so Launchpad, Spotlight and the Dock find it. The app is a tiny launcher (a shell script and
/// the site's icon) that asks Drift, through drift://open, for the site in a Little Window; opened
/// again, it brings that window back rather than making another. Delete the app to uninstall it.
@MainActor
enum SiteApps {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Drift Apps", isDirectory: true)
    }

    static func install(url: String, title: String, icon: NSImage?, browser: DriftBrowser?, window: NSWindow?, toast: @escaping (String) -> Void) {
        guard let u = URL(string: url), ["http", "https"].contains(u.scheme ?? ""), let host = u.host else {
            toast("Only Websites Can Be Installed as Apps"); return
        }
        let alert = NSAlert()
        alert.messageText = "Install Site as App"
        alert.informativeText = "It opens \(host) in its own window and appears in Launchpad, Spotlight and the Dock. It goes in Applications ▸ Drift Apps."
        let field = NSTextField(string: defaultName(title: title, host: host))
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Install")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            let name = sanitize(field.stringValue.isEmpty ? host : field.stringValue)
            touchIcon(browser) { touch in
                let art = appIcon(touch ?? icon, fullBleed: touch != nil, letter: name)
                do {
                    let app = try write(name: name, url: url, icon: art)
                    toast("Installed “\(name)” in Drift Apps")
                    NSWorkspace.shared.activateFileViewerSelecting([app])
                } catch {
                    DriftLog.note("site apps: installing \(host) failed: \(error.localizedDescription)")
                    toast("Couldn’t Install the App")
                }
            }
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: finish) } else { finish(alert.runModal()) }
    }

    static func defaultName(title: String, host: String) -> String {
        let t = AppBadge.read(title).title
        // "Inbox - Gmail" → "Gmail": the site's name is usually the last part.
        let parts = t.components(separatedBy: CharacterSet(charactersIn: "-–—|·")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let last = parts.last, parts.count > 1, last.count <= 30 { return last }
        if !t.isEmpty, t.count <= 30 { return t }
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return (h.split(separator: ".").first.map(String.init) ?? h).capitalized
    }

    static func sanitize(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(60))
    }

    /// Writes the launcher; replaces an app of the same name.
    static func write(name: String, url: String, icon: NSImage) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = folder.appendingPathComponent(name + ".app", isDirectory: true)
        if fm.fileExists(atPath: app.path) { try fm.trashItem(at: app, resultingItemURL: nil) }
        let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        let driftID = Bundle.main.bundleIdentifier ?? "dev.drift.native"
        let slug = name.lowercased().filter { $0.isLetter && $0.isASCII || $0.isNumber }
        let plist: [String: Any] = [
            "CFBundleExecutable": "launch", "CFBundleIdentifier": "\(driftID).app.\(slug.isEmpty ? "site" : slug)",
            "CFBundleName": name, "CFBundleDisplayName": name, "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "LSUIElement": true,
            "LSMinimumSystemVersion": "13.0", "DriftSiteURL": url,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        let enc = url.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? url
        let script = "#!/bin/sh\nexec /usr/bin/open -b '\(driftID)' 'drift://open?url=\(enc)&little=1&app=1'\n"
        let exe = macos.appendingPathComponent("launch")
        try script.write(to: exe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        NSWorkspace.shared.setIcon(icon, forFile: app.path, options: [])
        return app
    }

    /// The page's apple-touch-icon (or its largest declared icon), downloaded; nil when it has none.
    private static func touchIcon(_ browser: DriftBrowser?, done: @escaping (NSImage?) -> Void) {
        guard let browser else { return done(nil) }
        let js = """
        (() => { const ls = [...document.querySelectorAll('link[rel~="apple-touch-icon"],link[rel~="apple-touch-icon-precomposed"],link[rel~="icon"]')];
          const size = l => Math.max(0, ...String(l.sizes || '').split(/\\s+/).map(s => parseInt(s) || 0)) + (l.rel.includes('apple') ? 1000 : 0);
          ls.sort((a, b) => size(b) - size(a)); return ls[0]?.href || ''; })()
        """
        let p: [String: Any] = ["expression": js, "returnByValue": true]
        guard let pd = try? JSONSerialization.data(withJSONObject: p), let params = String(data: pd, encoding: .utf8) else { return done(nil) }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: params) { result, _ in
            let o = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            guard let href = (o?["result"] as? [String: Any])?["value"] as? String, let url = URL(string: href),
                  ["http", "https"].contains(url.scheme ?? "") else { return done(nil) }
            Task {
                let data = try? await URLSession.shared.data(from: url).0
                let img = data.flatMap(NSImage.init(data:))
                await MainActor.run { done(img.flatMap { $0.size.width >= 64 ? $0 : nil }) }
            }
        }
    }

    /// A macOS app icon: a rounded square with the site's icon, full size when it's a touch icon,
    /// or centred on white; the name's first letter when there's no icon at all.
    static func appIcon(_ source: NSImage?, fullBleed: Bool, letter name: String) -> NSImage {
        let side: CGFloat = 1024, inset: CGFloat = 100
        let tile = NSRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
            shadow.shadowBlurRadius = 24
            shadow.shadowOffset = NSSize(width: 0, height: -10)
            shadow.set()
            NSColor.white.setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
            shape.addClip()
            if let source, fullBleed {
                source.draw(in: tile)
            } else if let source {
                let s = tile.width * 0.56
                source.draw(in: NSRect(x: tile.midX - s / 2, y: tile.midY - s / 2, width: s, height: s))
            } else {
                let l = String(name.prefix(1)).uppercased() as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 460, weight: .semibold), .foregroundColor: NSColor.darkGray]
                let sz = l.size(withAttributes: attrs)
                l.draw(at: NSPoint(x: tile.midX - sz.width / 2, y: tile.midY - sz.height / 2), withAttributes: attrs)
            }
            return true
        }
    }
}
