import AppKit
import Foundation
import NetCheckCore

/// App state: runs checks on demand and drives the optional automatic retry.
///
/// Nothing is checked in the background on its own. A check happens only when the
/// user asks for one, or while the user has automatic retry switched on.
@MainActor
final class AppModel: ObservableObject {
    private enum Source {
        case manual
        case retry
    }

    @Published private(set) var state: ConnectionState?
    @Published private(set) var isChecking = false
    @Published private(set) var isConfigured = true
    @Published private(set) var lastChecked: Date?
    @Published private(set) var lastReport: CheckReport?
    @Published private(set) var nextRetry: Date?

    /// Automatic retry. It switches itself off as soon as either address responds.
    @Published var retryEnabled = false {
        didSet {
            guard retryEnabled != oldValue else { return }
            if retryEnabled { startRetry() } else { stopRetry() }
        }
    }

    private let settings: AppSettings
    private let checker: ConnectivityChecker
    private let notifier: any Notifying
    private let openURL: @MainActor (_ url: URL, _ activating: Bool) -> Void
    private let retryDelay: () -> TimeInterval
    private var retryTask: Task<Void, Never>?

    /// The optional parameters exist so tests can replace the outside world.
    /// - Parameters:
    ///   - notifier: defaults to the real Notification Center.
    ///   - openURL: opens an address in the browser, bringing it to the front or not.
    ///   - retryDelay: seconds between retry checks; defaults to the user's setting.
    init(
        settings: AppSettings = AppSettings(),
        checker: ConnectivityChecker = ConnectivityChecker(),
        notifier: (any Notifying)? = nil,
        openURL: (@MainActor (_ url: URL, _ activating: Bool) -> Void)? = nil,
        retryDelay: (() -> TimeInterval)? = nil
    ) {
        let notifier = notifier ?? Notifier.shared
        self.settings = settings
        self.checker = checker
        self.notifier = notifier
        self.openURL = openURL ?? AppModel.openInBrowser
        self.retryDelay = retryDelay ?? { TimeInterval(settings.retryMinutes * 60) }

        // Buttons on the notifications.
        notifier.setHandler(for: .enableRetry) { [weak self] in
            self?.retryEnabled = true
        }
        notifier.setHandler(for: .openPortal) { [weak self] in
            self?.openPortal()
        }
    }

    static func openInBrowser(_ url: URL, activating: Bool) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activating
        NSWorkspace.shared.open(url, configuration: configuration)
    }

    // MARK: Presentation

    var indicator: StatusIndicator {
        if isChecking { return .checking }
        switch state {
        case nil: return .unknown
        case .connected: return .connected
        case .portalAvailable: return .portalAvailable
        case .offline: return retryEnabled ? .retrying : .offline
        }
    }

    var statusTitle: String {
        if isChecking { return String(localized: "Checking…") }
        if !isConfigured { return String(localized: "Add an address in Settings") }
        switch state {
        case nil: return String(localized: "Not checked yet")
        case .connected: return String(localized: "Connected")
        case .portalAvailable: return String(localized: "Portal available — sign in")
        case .offline(vpnActive: true): return String(localized: "Offline (VPN active)")
        case .offline(vpnActive: false): return String(localized: "Offline")
        }
    }

    var portalURL: URL? { settings.portalURL }

    var retryMinutes: Int { settings.retryMinutes }

    /// What each address answered in the last check, ready to show.
    var detailLines: [String] {
        lastReport.map(CheckDetails.lines(for:)) ?? []
    }

    // MARK: Actions

    func checkNow() {
        Task { await check() }
    }

    /// Runs a check the user asked for and waits for its result.
    func check() async {
        await performCheck(source: .manual)
    }

    /// Opens the portal page in the browser.
    /// - Parameter activating: whether the browser comes to the front.
    func openPortal(activating: Bool = true) {
        guard let url = settings.portalURL else { return }
        openURL(url, activating)
    }

    // MARK: Checking

    private func performCheck(source: Source) async {
        guard !isChecking else { return }
        let configuration = settings.configuration
        isConfigured = !configuration.isEmpty
        guard isConfigured else {
            state = nil
            lastReport = nil
            retryEnabled = false
            return
        }

        isChecking = true
        let report = await checker.check(configuration)
        isChecking = false

        let previousState = state
        state = report.state
        lastReport = report
        lastChecked = Date()
        announce(report.state, previousState: previousState, source: source)
    }

    private func announce(_ state: ConnectionState, previousState: ConnectionState?, source: Source) {
        let wasRetrying = retryEnabled
        switch state {
        case .connected:
            // A manual check that finds internet needs no banner: the icon says it.
            if wasRetrying {
                notifier.post(
                    title: String(localized: "Connected to the internet"),
                    body: String(localized: "Automatic retry has been turned off."),
                    offering: nil
                )
            }
        case .portalAvailable:
            if wasRetrying {
                notifier.post(
                    title: String(localized: "Portal available"),
                    body: String(localized: "Sign in to the portal to get online. Automatic retry has been turned off."),
                    offering: .openPortal
                )
            } else if source == .manual {
                notifier.post(
                    title: String(localized: "Portal available"),
                    body: String(localized: "Sign in to the portal to get online."),
                    offering: .openPortal
                )
            }
            // The only thing left to do is sign in, so bring the portal page up.
            // Only when the portal has just become available: checking again while
            // still at the portal must not pile up browser tabs.
            if settings.opensPortalAutomatically, previousState != .portalAvailable {
                // A check the user asked for may take the screen. One that ran on
                // its own opens the page behind whatever the user is doing, so
                // keystrokes meant for another app never land in the sign-in form.
                openPortal(activating: source == .manual)
            }
        case let .offline(vpnActive):
            // Retry attempts that still fail stay silent; only a manual check reports it.
            if source == .manual {
                notifier.post(
                    title: String(localized: "No internet connection"),
                    body: vpnActive
                        ? String(localized: "Neither address responded. The VPN is active and may be hiding the portal.")
                        : String(localized: "Neither address responded."),
                    // Nothing to offer when the retry is already running.
                    offering: wasRetrying ? nil : .enableRetry
                )
            }
        }
        if wasRetrying, !state.isOffline {
            retryEnabled = false
        }
    }

    // MARK: Automatic retry

    private func startRetry() {
        retryTask?.cancel()
        retryTask = Task {
            // Switched on without a known outage: find out where things stand first.
            if !(state?.isOffline ?? false) {
                await performCheck(source: .retry)
            }
            while !Task.isCancelled, retryEnabled {
                let interval = retryDelay()
                nextRetry = Date().addingTimeInterval(interval)
                try? await Task.sleep(for: .seconds(interval))
                if Task.isCancelled { break }
                await performCheck(source: .retry)
            }
        }
    }

    private func stopRetry() {
        retryTask?.cancel()
        retryTask = nil
        nextRetry = nil
    }
}
