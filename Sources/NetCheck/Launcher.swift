import Foundation
import NetCheckCore

@main
enum Launcher {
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
        NetCheckApp.main()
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
