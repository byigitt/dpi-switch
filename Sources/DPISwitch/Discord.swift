import AppKit

/// Opens Discord with the proxy in its environment.
///
/// Discord itself follows the system proxy, but its updater ignores automatic
/// (PAC) settings and gets stuck unless it finds the proxy there. A Discord
/// opened from the Dock lacks it, so `ensureProxy` restarts that one.
@MainActor
final class Discord {
    private nonisolated static let bundleID = "com.hnc.Discord"

    /// The proxy to use, or nil while the bypass is off.
    var proxyURL: String?
    private var restarting = false
    private var lastOpen: ContinuousClock.Instant?

    /// The running Discords that got a proxy from us, as "pid proxy". macOS
    /// does not show another app's environment, so it has to be remembered,
    /// also for the next run of this app.
    private var known = Set(UserDefaults.standard.stringArray(forKey: "discords") ?? []) {
        didSet { UserDefaults.standard.set(Array(known), forKey: "discords") }
    }

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app, app.bundleIdentifier == Self.bundleID else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated { self?.launched(pid) }
        }
    }

    private var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
    }

    /// Opens Discord, or brings it to the front. False when it is not installed.
    func open() -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
        else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        if let proxyURL {
            configuration.environment = ["HTTPS_PROXY": proxyURL, "HTTP_PROXY": proxyURL]
            if running.isEmpty { lastOpen = .now }
        }
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        return true
    }

    private func launched(_ pid: pid_t) {
        // Discord starts a second copy of itself, which inherits the proxy.
        if let proxyURL, let lastOpen, lastOpen.duration(to: .now) < .seconds(15) {
            let alive = Set(running.map { "\($0.processIdentifier)" })
            known = known.filter { alive.contains(String($0.prefix { $0 != " " })) }
                .union(["\(pid) \(proxyURL)"])
        }
        ensureProxy()
    }

    /// Restarts a running Discord that did not get the current proxy from us.
    func ensureProxy() {
        guard let proxyURL, !restarting,
              running.contains(where: { !known.contains("\($0.processIdentifier) \(proxyURL)") })
        else { return }
        restarting = true
        Task {
            await quit()
            restarting = false
            _ = open()
        }
    }

    private func quit() async {
        running.forEach { $0.terminate() }
        await waitForExit(seconds: 5)
        running.forEach { $0.forceTerminate() }
        await waitForExit(seconds: 2)
    }

    private func waitForExit(seconds: Int) async {
        for _ in 0..<(seconds * 10) where !running.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
