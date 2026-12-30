import AppKit
import ServiceManagement

/// Runs `work` outside the main queue. Quitting and alerts run a nested event
/// loop, which would keep the queue, and so the engine, from moving on.
private func onRunLoop(_ work: @escaping @MainActor @Sendable () -> Void) {
    RunLoop.main.perform { MainActor.assumeIsolated(work) }
    CFRunLoopWakeUp(CFRunLoopGetMain())
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = Engine()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let power = NSSwitch()
    private let status = NSTextField(labelWithString: "")
    private let loginItem = NSMenuItem(
        title: "Oturum Açılınca Başlat", action: #selector(toggleLoginItem), keyEquivalent: ""
    )
    private var openDiscordWhenOn = false
    private var signalSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_: Notification) {
        item.menu = makeMenu()

        // `kill` and install.sh quit the app the same way the menu does.
        signal(SIGTERM, SIG_IGN)
        signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signalSource?.setEventHandler { onRunLoop { NSApp.terminate(nil) } }
        signalSource?.resume()

        engine.onChange = { [weak self] in self?.stateChanged($0) }
        show(engine.state)
        engine.activate()
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        // Reply from the run loop: spoofdpi may already be stopped.
        engine.shutDown { DispatchQueue.main.async { NSApp.reply(toApplicationShouldTerminate: true) } }
        return .terminateLater
    }

    // MARK: State

    private func stateChanged(_ state: Engine.State) {
        show(state)
        switch state {
        case .on where openDiscordWhenOn:
            launchDiscord()
        case .failed(let message):
            openDiscordWhenOn = false
            let alert = NSAlert()
            alert.messageText = "DPI Switch açılamadı"
            alert.informativeText = message
            NSApp.activate()
            onRunLoop { alert.runModal() }
        case .off:
            openDiscordWhenOn = false
        default:
            break
        }
    }

    private func show(_ state: Engine.State) {
        let symbol = switch state {
        case .on: "bolt.shield.fill"
        case .off: "shield.slash"
        case .starting, .stopping: "shield.lefthalf.filled"
        case .failed: "exclamationmark.shield"
        }
        let text = "DPI Switch: \(label(state))"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)?
            .withSymbolConfiguration(.init(pointSize: 19, weight: .medium))
        item.button?.toolTip = text
        status.stringValue = label(state)
        power.state = isOn ? .on : .off
    }

    private func label(_ state: Engine.State) -> String {
        switch state {
        case .on: "Açık"
        case .off: "Kapalı"
        case .starting: "Açılıyor…"
        case .stopping: "Kapanıyor…"
        case .failed: "Hata"
        }
    }

    // MARK: Actions

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let row = NSMenuItem()
        row.view = makePowerRow()
        menu.addItem(row)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Discord'u Aç", action: #selector(openDiscord), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Çık", action: #selector(quit), keyEquivalent: "q")
        return menu
    }

    /// The title and state on the left, the switch on the right.
    private func makePowerRow() -> NSView {
        let title = NSTextField(labelWithString: "DPI Switch")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        power.target = self
        power.action = #selector(toggle)
        power.setAccessibilityLabel("DPI Switch")

        let labels = NSStackView(views: [title, status])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 1
        let row = NSStackView(views: [labels, NSView(), power])
        row.edgeInsets = NSEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        row.frame = NSRect(x: 0, y: 0, width: 240, height: 46)
        row.autoresizingMask = .width
        return row
    }

    func menuWillOpen(_: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private var isOn: Bool {
        if case .failed = engine.state { return false }
        return engine.wanted
    }

    @objc private func toggle() { engine.setWanted(!isOn) }

    @objc private func openDiscord() {
        if engine.state == .on { return launchDiscord() }
        openDiscordWhenOn = true
        if !isOn { engine.setWanted(true) }
    }

    private func launchDiscord() {
        openDiscordWhenOn = false
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.hnc.Discord") else {
            let alert = NSAlert()
            alert.messageText = "Discord bulunamadı"
            NSApp.activate()
            alert.runModal()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // Discord itself follows the system proxy; its updater reads these.
        configuration.environment = ["HTTPS_PROXY": engine.proxyURL, "HTTP_PROXY": engine.proxyURL]
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
