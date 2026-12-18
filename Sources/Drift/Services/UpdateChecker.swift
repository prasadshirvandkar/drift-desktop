import AppKit

/// Asks GitHub for Drift's latest release (UpdateCheck decides what to make of it) and shows a
/// toast when there is a newer one. It only tells: nothing is downloaded or installed.
/// The request: GET https://api.github.com/repos/prasadshirvandkar/drift-desktop/releases/latest
/// with User-Agent "Drift" and GitHub's JSON Accept header, no cookies, nothing else.
@MainActor
final class UpdateChecker {
    static let shared = UpdateChecker()

    private weak var app: AppDelegate?
    private var running = false

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    /// At launch: checks when Settings allow it and the last check was over a day ago.
    func checkAtLaunch(app: AppDelegate) {
        self.app = app
        let s = app.store.settings
        guard UpdateCheck.shouldCheck(.launch, enabled: s.checkForUpdates, lastCheck: s.lastUpdateCheck, now: Date()) else { return }
        // Off the launch's busy moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.check(.launch) }
    }

    /// Drift ▸ Check for Updates…
    func checkNow(app: AppDelegate) {
        self.app = app
        check(.manual)
    }

    private func check(_ trigger: UpdateCheck.Trigger) {
        guard !running, let app else { return }
        running = true
        Task { [weak self] in
            let result = await Self.fetch()
            guard let self else { return }
            self.running = false
            self.finish(result, trigger: trigger, app: app)
        }
    }

    /// Runs on URLSession's own queue; nothing from the user goes with it.
    nonisolated private static func fetch() async -> Result<UpdateCheck.Release, Error> {
        var request = URLRequest(url: UpdateCheck.latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue(UpdateCheck.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            return .success(try UpdateCheck.parse(data))
        } catch {
            return .failure(error)
        }
    }

    private func finish(_ result: Result<UpdateCheck.Release, Error>, trigger: UpdateCheck.Trigger, app: AppDelegate) {
        switch result {
        case .failure(let error):
            DriftLog.note("update check failed: \(error.localizedDescription)")
            // Automatic checks fail quietly and try again next launch.
            guard trigger == .manual else { return }
            alert("Drift couldn't check for updates", "\(error.localizedDescription)")
        case .success(let release):
            app.store.settings.lastUpdateCheck = Date()
            let current = Self.currentVersion
            switch UpdateCheck.outcome(current: current, latest: release, skipped: app.store.settings.skippedUpdateVersion, trigger: trigger) {
            case .upToDate:
                if trigger == .manual { alert("You're up to date (\(current))", "Drift \(current) is the newest version.") }
            case .available(let version, let release):
                announce(version.description, page: release.pageURL, app: app)
            }
        }
    }

    /// The toast stays until it is answered: its button's menu has Download, Later and Skip This
    /// Version; the ✕ is Later.
    private func announce(_ version: String, page: String, app: AppDelegate) {
        guard let window = app.main else { return }
        let action = ShinyToast.Action(title: "Update", run: {}, anchored: { [weak app, weak window] view, rect in
            let menu = NSMenu()
            menu.addItem(ClosureMenuItem("Download") {
                window?.hideToast()
                app?.main?.openInNewTab(page)
            })
            menu.addItem(ClosureMenuItem("Later") { window?.hideToast() })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem("Skip This Version") {
                window?.hideToast()
                app?.store.settings.skippedUpdateVersion = version
            })
            menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.minY - 4), in: view)
        })
        window.showToast("Drift \(version) is available", action: action, onClose: {})
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: "OK")
        a.runModal()
    }
}

/// A menu item that runs a closure.
private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}
