import AppKit
import DriftCEF

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--mcp" {
    MCPConnection.bridge(path: CommandLine.arguments[2])
}

MainActor.assumeIsolated {
    // Start-up phases count from here, before AppDelegate decodes the data folder's files.
    Perf.launch()
    // Order matters: the CefAppProtocol NSApplication must exist before Chromium
    // initializes, and Chromium must be initialized before any browser is made.
    let app = DriftApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    Perf.phase("storeLoaded")

    // The newest copy of Drift runs: an older install opens a newer one, and an older
    // Drift holding the profile quits rather than receiving this launch (NewestCopy).
    NewestCopy.openNewerInstalledCopy()
    NewestCopy.replaceOlderRunningCopy()

    // The icon picked in Settings, before the Dock first shows the running app.
    AppIconManager.shared.applyAtLaunch()

    // Passwords and cookies staged by the import go into the profile while no
    // Chromium has it open: before initializing, and only when no other Drift runs.
    // The run loop has not started, so the list can still hold a Drift that just quit.
    let me = ProcessInfo.processInfo.processIdentifier
    let profileIsFree = !NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0.processIdentifier != me && kill($0.processIdentifier, 0) == 0 })
    DriftLog.startSession(owner: profileIsFree)
    // Cookies and passwords move from the mock keychain to Drift's Keychain item first,
    // staged imports included, so everything below writes with the key Chromium reads.
    SafeStorage.prepare(profileIsFree: profileIsFree)
    if profileIsFree {
        let profile = AppPaths.chromiumCache.appendingPathComponent("Default", isDirectory: true)
        if CredentialImport.hasPending { CredentialImport.applyPending(root: AppPaths.chromiumCache) }
        CredentialImport.repairImportedCookies(profileDir: profile)
        // WebKit's data for a deleted profile goes with its Chromium folder (PageEngines).
        ProfileCleanup.removed = { name in MainActor.assumeIsolated { WebKitStores.removeProfile(folderName: name) } }
        ProfileCleanup.run()
    }

    NativeMessagingHosts.link(into: AppPaths.chromiumCache)

    let extensions = ExtensionStore.loadList(profileIsFree: profileIsFree)
    DriftCEFRuntime.setExtensionPaths(extensions.paths, profiles: extensions.profiles)
    if let p = extensions.profiles { DriftLog.note("extension profiles: \(p)") }

    // Chromium's language follows macOS as in Chrome and Arc: it picks the voice for speech
    // without a lang (#167), Chromium's own pages and dialogs, and pages' default date format.
    let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("Chromium Embedded Framework.framework")
    let locale = ChromiumLocale.pick(available: framework.flatMap { Bundle(url: $0) }?.localizations ?? [],
                                     preferredLanguages: Locale.preferredLanguages)
    DriftLog.note("chromium locale: \(locale ?? "en-US (default)") for \(Locale.preferredLanguages.prefix(3).joined(separator: ","))")
    let useChromeStyle = ProcessInfo.processInfo.environment["DRIFT_CHROME_STYLE"] == "1"
    let started = DriftCEFRuntime.initialize(withCachePath: AppPaths.chromiumCache.path,
                                           userAgentProduct: "",
                                           logPath: AppPaths.log.path,
                                           locale: locale,
                                           useChromeStyle: useChromeStyle,
                                           useMockKeychain: !SafeStorage.usesKeychain)
    if !started && DriftCEFRuntime.anotherInstanceWasNotified() {
        // The running Drift got our command line; just activate it.
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "dev.drift.native")
            .first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }?
            .activate()
        exit(0)
    }
    if !started {
        let alert = AppDialog(title: "Drift could not start Chromium",
                              message: "Chromium Embedded Framework failed to initialize. See \(AppPaths.log.path).")
        alert.runModal()
        exit(1)
    }

    ChromiumBluetoothCache.install()
    ChromiumDockTile.install()

    // Only now: the "another Drift is running" and failed-start exits above leave no session marker.
    Perf.phase("chromiumStarted")
    let info = Bundle.main.infoDictionary
    PerfRecorder.configure(owner: profileIsFree,
                           recording: PerfSessionRules.recording(setting: delegate.store.settings.perfRecording,
                                                                 environment: ProcessInfo.processInfo.environment),
                           config: .init(folder: AppPaths.file("Perf"), chromiumFolder: AppPaths.chromiumCache),
                           craVersion: "\(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "?"))",
                           chromiumVersion: DriftCEFRuntime.chromiumVersion(), onboarding: delegate.needsOnboarding)

    // Belt and braces: Chromium's run loop drives NSApplication and should call
    // applicationDidFinishLaunching, but bootstrapping is idempotent either way.
    DispatchQueue.main.async { delegate.bootstrapIfNeeded() }
    HitchMonitor.startIfRequested()
    DriftCEFRuntime.runMessageLoop()
    PerfRecorder.quit()
    // A log that ends without this line ended in a crash or a forced quit.
    DriftLog.note("Drift quits")
    DriftLog.flush()
    delegate.applicationWillShutdown()
    DriftCEFRuntime.shutdown()
}
