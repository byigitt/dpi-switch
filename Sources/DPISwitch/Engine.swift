import Foundation
import Network

/// Keeps one spoofdpi process in line with `wanted` and the current network.
@MainActor
final class Engine {
    enum State: Equatable {
        case off, starting, on, stopping
        case failed(String)
    }

    private(set) var state = State.off {
        didSet { if state != oldValue { onChange(state) } }
    }
    var onChange: (State) -> Void = { _ in }

    /// Whether the user wants the bypass on. Survives a restart of the app.
    private(set) var wanted = UserDefaults.standard.bool(forKey: "enabled")

    var proxyURL: String { "http://127.0.0.1:\(port)" }

    private var port: UInt16 = 0
    private var process: Process?
    /// Closing this makes the supervisor stop spoofdpi. The kernel closes it
    /// too when this app dies, so a crash cannot leave the proxy behind.
    private var lifeline: FileHandle?
    private var failure: String?
    private var quitting: (() -> Void)?

    private let monitor = NWPathMonitor()
    private var network: String?
    private var runningNetwork: String?
    private var restart: Task<Void, Never>?

    /// Runs its arguments until they exit or stdin closes, whichever is first.
    /// SIGTERM lets spoofdpi restore the system proxy setting. Its output goes
    /// through a relay that outlives this app: writing to a closed pipe would
    /// kill spoofdpi before it restores the setting.
    private static let supervisor = """
        exec 3<&0
        "$@" </dev/null 3<&- > >(
            trap '' PIPE
            exec 3<&-
            while IFS= read -r line; do printf '%s\\n' "$line"; done 2>/dev/null
        ) 2>&1 &
        pid=$!
        { cat <&3; kill "$pid"; } >/dev/null 2>&1 &
        exec 3<&-
        wait "$pid"
        """

    func activate() {
        monitor.pathUpdateHandler = { path in
            let network = Self.identity(of: path)
            MainActor.assumeIsolated { self.networkChanged(to: network) }
        }
        monitor.start(queue: .main)
        if wanted { state = .starting }
    }

    func setWanted(_ on: Bool) {
        wanted = on
        UserDefaults.standard.set(on, forKey: "enabled")
        failure = nil
        reconcile()
    }

    /// Stops spoofdpi without forgetting `wanted`, then calls `done`.
    func shutDown(_ done: @escaping () -> Void) {
        quitting = done
        reconcile()
    }

    private func reconcile() {
        let shouldRun = wanted && quitting == nil && failure == nil
        if process != nil {
            if !shouldRun || runningNetwork != network {
                state = .stopping
                stop()
            }
        } else if let quitting {
            quitting()
        } else if let failure {
            state = .failed(failure)
        } else if !wanted {
            state = .off
        } else {
            state = .starting
            if network != nil { start() }
        }
    }

    // MARK: Network

    /// Names the physical network, or nil when offline. Tunnels are left out:
    /// spoofdpi configures the physical interface even under a VPN.
    private nonisolated static func identity(of path: NWPath) -> String? {
        guard path.status == .satisfied,
              let interface = path.availableInterfaces.first(where: { $0.type != .other })
        else { return nil }
        return "\(interface.name) \(path.gateways)"
    }

    private func networkChanged(to new: String?) {
        // Going offline needs no action; the next network decides.
        guard let new, new != network else { return }
        restart?.cancel()
        restart = Task {
            // A new network reports several paths while it settles.
            if network != nil { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled else { return }
            network = new
            failure = nil
            reconcile()
        }
    }

    // MARK: Process

    private func start() {
        guard let binary = ["/opt/homebrew/bin/spoofdpi", "/usr/local/bin/spoofdpi"]
            .first(where: FileManager.default.isExecutableFile)
        else { return fail("SpoofDPI kurulu değil. Terminalde şunu çalıştır: brew install spoofdpi") }
        // A steady port keeps a Discord that is already open working.
        guard let port = Self.freePort(18181) ?? Self.freePort(0) else { return fail("Boş port bulunamadı.") }
        self.port = port
        runningNetwork = network

        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [
            "-c", Self.supervisor, "bash", binary,
            "--clean", "--no-tui", "--auto-configure-network",
            "--listen-addr", "127.0.0.1:\(port)",
            "--dns-mode", "https", "--dns-https-url", "https://1.1.1.1/dns-query",
            "--desync-tls-split-mode", "chunk:1",
        ]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { _ in
            Task { @MainActor in self.exited() }
        }
        do { try process.run() } catch { return fail(error.localizedDescription) }
        self.process = process
        startedAt = .now
        lifeline = input.fileHandleForWriting

        Task {
            // Read to the end, or spoofdpi blocks on a full pipe.
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    handle(line, from: process)
                }
            } catch {}
        }
    }

    private func handle(_ line: String, from source: Process) {
        guard source === process, state == .starting else { return }
        // spoofdpi keeps running without the system proxy, which would look on
        // while nothing goes through it.
        if line.contains("failed to configure system network") {
            failure = "Sistem proxy ayarı değiştirilemedi."
            reconcile()
        } else if line.contains("server started on") {
            state = .on
        } else if line.hasPrefix("FTL") || line.hasPrefix("ERR") {
            lastError = line
        }
    }

    private var lastError: String?
    private var startedAt = ContinuousClock.now

    private func stop() {
        try? lifeline?.close()
        lifeline = nil
    }

    private func exited() {
        // After a crash a new run also clears the proxy setting the old one
        // left. One that dies soon after its start would only do so again.
        if lifeline != nil, startedAt.duration(to: .now) < .seconds(10) {
            failure = "SpoofDPI beklenmedik şekilde kapandı." + (lastError.map { "\n\($0)" } ?? "")
        }
        stop()
        process = nil
        lastError = nil
        reconcile()
    }

    private func fail(_ message: String) {
        failure = message
        state = .failed(message)
    }

    /// `port` if it is free, or any free one for 0.
    private static func freePort(_ port: UInt16) -> UInt16? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        // As spoofdpi does, ignore old connections that are still closing.
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        return withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0
            }
        } ? UInt16(bigEndian: address.sin_port) : nil
    }
}
