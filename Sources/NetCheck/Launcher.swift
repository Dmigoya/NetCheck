import AppKit
import NetCheckCore

@main
enum Launcher {
    /// `NSApplication` keeps only a weak reference to its delegate.
    @MainActor private static let appDelegate = AppDelegate()

    @MainActor
    static func main() {
        // `NetCheck --check` runs one check in the terminal and exits.
        // Handy for diagnosing what each address answers.
        if CommandLine.arguments.contains("--check") {
            Task {
                let code = await runSingleCheck()
                exit(code)
            }
            dispatchMain()
        }

        // A menu bar app: no Dock icon, no main window.
        let application = NSApplication.shared
        application.delegate = appDelegate
        application.setActivationPolicy(.accessory)
        application.run()
    }

    private static func runSingleCheck() async -> Int32 {
        let configuration = AppSettings().configuration
        guard !configuration.isEmpty else {
            print("No address configured.")
            return 2
        }
        let report = await ConnectivityChecker().check(configuration)
        // The same lines the menu shows under "Details".
        CheckDetails.lines(for: report).forEach { print($0) }
        switch report.state {
        case .connected:
            print("State: connected")
            return 0
        case .portalAvailable:
            print("State: portal available")
            return 1
        case let .offline(vpnActive):
            print("State: offline\(vpnActive ? " (VPN active)" : "")")
            return 1
        }
    }
}
