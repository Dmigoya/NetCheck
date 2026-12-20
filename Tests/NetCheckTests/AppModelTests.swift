import XCTest
@testable import NetCheck
import NetCheckCore

/// Answers each host with a scripted sequence of results; the last one repeats.
private actor ScriptedProber: Probing {
    private var script: [String: [ProbeResult]]

    init(_ script: [String: [ProbeResult]]) {
        self.script = script
    }

    func probe(_ url: URL) async -> ProbeResult {
        let host = url.host ?? ""
        guard var remaining = script[host], !remaining.isEmpty else { return .unreachable(reason: "no route") }
        let next = remaining.removeFirst()
        if !remaining.isEmpty { script[host] = remaining }
        return next
    }
}

@MainActor
private final class FakeNotifier: Notifying {
    private(set) var offers: [NotificationAction?] = []
    private var handlers: [NotificationAction: () -> Void] = [:]

    func post(title: String, body: String, offering action: NotificationAction?) {
        offers.append(action)
    }

    func setHandler(for action: NotificationAction, _ handler: @escaping () -> Void) {
        handlers[action] = handler
    }

    /// Simulates the user pressing the button on a notification.
    func press(_ action: NotificationAction) {
        handlers[action]?()
    }
}

@MainActor
private final class BrowserSpy {
    struct Opening: Equatable {
        let url: URL
        let activating: Bool
    }

    private(set) var openings: [Opening] = []

    func open(_ url: URL, activating: Bool) {
        openings.append(Opening(url: url, activating: activating))
    }
}

@MainActor
final class AppModelTests: XCTestCase {
    private let internetHost = "internet.test"
    private let portalHost = "portal.test"
    private let portalURL = URL(string: "https://portal.test:8443")!

    private var defaultsName = ""
    private var defaults: UserDefaults!
    private var notifier: FakeNotifier!
    private var browser: BrowserSpy!

    override func setUp() async throws {
        defaultsName = "NetCheckTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: defaultsName)
        defaults.set("https://internet.test/generate_204", forKey: SettingsKey.internetAddress)
        defaults.set(portalURL.absoluteString, forKey: SettingsKey.portalAddress)
        notifier = FakeNotifier()
        browser = BrowserSpy()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: defaultsName)
    }

    private var internetAnswers: ProbeResult { .responded(status: 204, finalHost: internetHost) }
    private var portalAnswers: ProbeResult { .responded(status: 200, finalHost: portalHost) }
    private var silence: ProbeResult { .unreachable(reason: "timed out") }

    private func makeModel(_ script: [String: [ProbeResult]]) -> AppModel {
        let browser = self.browser!
        return AppModel(
            settings: AppSettings(defaults: defaults),
            checker: ConnectivityChecker(prober: ScriptedProber(script), vpnIsActive: { false }),
            notifier: notifier,
            openURL: { url, activating in browser.open(url, activating: activating) },
            retryDelay: { 0.05 }
        )
    }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Opening the portal

    func testManualCheckThatFindsThePortalOpensItInFront() async {
        let model = makeModel([portalHost: [portalAnswers]])
        await model.check()
        XCTAssertEqual(model.state, .portalAvailable)
        XCTAssertEqual(browser.openings, [.init(url: portalURL, activating: true)])
        XCTAssertEqual(notifier.offers, [.openPortal])
    }

    func testCheckingAgainWhileAtThePortalDoesNotOpenItTwice() async {
        let model = makeModel([portalHost: [portalAnswers]])
        await model.check()
        await model.check()
        XCTAssertEqual(browser.openings.count, 1)
    }

    func testPortalOpensAgainAfterItWentAwayAndCameBack() async {
        let model = makeModel([portalHost: [portalAnswers, silence, portalAnswers]])
        await model.check()
        await model.check()
        XCTAssertEqual(model.state, .offline(vpnActive: false))
        await model.check()
        XCTAssertEqual(browser.openings.count, 2)
    }

    func testPortalIsNotOpenedWhenTheSettingIsOff() async {
        defaults.set(false, forKey: SettingsKey.opensPortalAutomatically)
        let model = makeModel([portalHost: [portalAnswers]])
        await model.check()
        XCTAssertEqual(model.state, .portalAvailable)
        XCTAssertTrue(browser.openings.isEmpty)
        XCTAssertEqual(notifier.offers, [.openPortal])
    }

    func testNotificationButtonOpensThePortalInFront() async {
        defaults.set(false, forKey: SettingsKey.opensPortalAutomatically)
        let model = makeModel([portalHost: [portalAnswers]])
        await model.check()
        notifier.press(.openPortal)
        XCTAssertEqual(browser.openings, [.init(url: portalURL, activating: true)])
    }

    func testBeingConnectedOpensNothingAndStaysQuiet() async {
        let model = makeModel([internetHost: [internetAnswers], portalHost: [portalAnswers]])
        await model.check()
        XCTAssertEqual(model.state, .connected)
        XCTAssertTrue(browser.openings.isEmpty)
        XCTAssertTrue(notifier.offers.isEmpty)
    }

    // MARK: Offline and automatic retry

    func testOfflineNotificationOffersRetryAndItsButtonTurnsItOn() async {
        let model = makeModel([:])
        await model.check()
        XCTAssertEqual(model.state, .offline(vpnActive: false))
        XCTAssertEqual(notifier.offers, [.enableRetry])
        XCTAssertTrue(browser.openings.isEmpty)

        notifier.press(.enableRetry)
        XCTAssertTrue(model.retryEnabled)
        XCTAssertEqual(model.indicator, .retrying)
        model.retryEnabled = false
    }

    func testRetryThatFindsThePortalOpensItBehindAndStops() async {
        // The portal is silent for the manual check and answers on the first retry.
        let model = makeModel([portalHost: [silence, portalAnswers]])
        await model.check()
        XCTAssertEqual(model.state, .offline(vpnActive: false))

        model.retryEnabled = true
        await waitUntil { !model.retryEnabled }

        XCTAssertEqual(model.state, .portalAvailable)
        XCTAssertFalse(model.retryEnabled)
        XCTAssertNil(model.nextRetry)
        XCTAssertEqual(browser.openings, [.init(url: portalURL, activating: false)])
        XCTAssertEqual(notifier.offers, [.enableRetry, .openPortal])
    }

    func testRetryThatFindsInternetStopsWithoutOpeningAnything() async {
        // Each failed check asks the internet address twice; it answers on the first retry.
        let model = makeModel([internetHost: [silence, silence, internetAnswers]])
        await model.check()
        XCTAssertEqual(model.state, .offline(vpnActive: false))

        model.retryEnabled = true
        await waitUntil { !model.retryEnabled }

        XCTAssertEqual(model.state, .connected)
        XCTAssertFalse(model.retryEnabled)
        XCTAssertTrue(browser.openings.isEmpty)
        XCTAssertEqual(notifier.offers, [.enableRetry, nil])
    }

    func testRetryKeepsGoingQuietlyWhileStillOffline() async {
        let model = makeModel([:])
        await model.check()
        model.retryEnabled = true
        let firstCheck = model.lastChecked
        await waitUntil { model.lastChecked != firstCheck }

        XCTAssertTrue(model.retryEnabled)
        XCTAssertEqual(model.state, .offline(vpnActive: false))
        // Only the manual check notified; the failed retry stayed silent.
        XCTAssertEqual(notifier.offers, [.enableRetry])
        model.retryEnabled = false
    }
}
