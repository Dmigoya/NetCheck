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
    private let notifier: Notifier
    private var retryTask: Task<Void, Never>?

    init(
        settings: AppSettings = AppSettings(),
        checker: ConnectivityChecker = ConnectivityChecker(),
        notifier: Notifier = .shared
    ) {
        self.settings = settings
        self.checker = checker
        self.notifier = notifier
        // The "Turn on automatic retry" button of the offline notification.
        notifier.onEnableRetry = { [weak self] in
            self?.retryEnabled = true
        }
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
        Task { await performCheck(source: .manual) }
    }

    func openPortal() {
        guard let url = settings.portalURL else { return }
        NSWorkspace.shared.open(url)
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
        state = report.state
        lastReport = report
        lastChecked = Date()
        announce(report.state, source: source)
    }

    private func announce(_ state: ConnectionState, source: Source) {
        let wasRetrying = retryEnabled
        switch state {
        case .connected:
            // A manual check that finds internet needs no banner: the icon says it.
            if wasRetrying {
                notifier.post(
                    title: String(localized: "Connected to the internet"),
                    body: String(localized: "Automatic retry has been turned off.")
                )
            }
        case .portalAvailable:
            if wasRetrying {
                notifier.post(
                    title: String(localized: "Portal available"),
                    body: String(localized: "Sign in to the portal to get online. Automatic retry has been turned off.")
                )
            } else if source == .manual {
                notifier.post(
                    title: String(localized: "Portal available"),
                    body: String(localized: "Sign in to the portal to get online.")
                )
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
                    offersRetry: !wasRetrying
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
                let interval = TimeInterval(settings.retryMinutes * 60)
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
