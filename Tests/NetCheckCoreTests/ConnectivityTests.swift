import XCTest
@testable import NetCheckCore

private struct FakeProber: Probing {
    let results: [String: ProbeResult]

    func probe(_ url: URL) async -> ProbeResult {
        results[url.host ?? ""] ?? .unreachable(reason: "no route")
    }
}

/// Answers each host with a scripted sequence of results; the last one repeats.
private actor ScriptedProber: Probing {
    private var script: [String: [ProbeResult]]
    private(set) var calls: [String: Int] = [:]

    init(_ script: [String: [ProbeResult]]) {
        self.script = script
    }

    func probe(_ url: URL) async -> ProbeResult {
        let host = url.host ?? ""
        calls[host, default: 0] += 1
        guard var remaining = script[host], !remaining.isEmpty else { return .unreachable(reason: "no route") }
        let next = remaining.removeFirst()
        if !remaining.isEmpty { script[host] = remaining }
        return next
    }
}

final class ConnectivityTests: XCTestCase {
    private let internetHost = "www.google.com"
    private let portalHost = "secure.etecsa.net"

    private var configuration: CheckConfiguration {
        CheckConfiguration(
            internetURL: URL(string: "https://www.google.com/generate_204"),
            portalURL: URL(string: "https://secure.etecsa.net:8443")
        )
    }

    private func state(
        _ results: [String: ProbeResult],
        vpn: Bool = false,
        configuration: CheckConfiguration? = nil
    ) async -> ConnectionState {
        let checker = ConnectivityChecker(prober: FakeProber(results: results), vpnIsActive: { vpn })
        return await checker.check(configuration ?? self.configuration).state
    }

    // MARK: The three states

    func testInternetAnswerMeansConnectedEvenWithoutPortal() async {
        // Typical VPN situation: online, portal not reachable.
        let result = await state([internetHost: .responded(status: 204, finalHost: internetHost)], vpn: true)
        XCTAssertEqual(result, .connected)
    }

    func testBothAnswersMeansConnected() async {
        let result = await state([
            internetHost: .responded(status: 204, finalHost: internetHost),
            portalHost: .responded(status: 200, finalHost: portalHost),
        ])
        XCTAssertEqual(result, .connected)
    }

    func testOnlyPortalAnswerMeansPortalAvailable() async {
        let result = await state([portalHost: .responded(status: 200, finalHost: portalHost)])
        XCTAssertEqual(result, .portalAvailable)
    }

    func testNoAnswerMeansOffline() async {
        let result = await state([:])
        XCTAssertEqual(result, .offline(vpnActive: false))
    }

    func testNoAnswerWithVPNIsFlagged() async {
        let result = await state([:], vpn: true)
        XCTAssertEqual(result, .offline(vpnActive: true))
    }

    // MARK: Second try before claiming "not connected"

    func testOneHiccupOnInternetAddressIsForgiven() async {
        let prober = ScriptedProber([
            internetHost: [.unreachable(reason: "timed out"), .responded(status: 204, finalHost: internetHost)],
        ])
        let checker = ConnectivityChecker(prober: prober, vpnIsActive: { false })
        let report = await checker.check(configuration)
        XCTAssertEqual(report.state, .connected)
        let internetCalls = await prober.calls[internetHost]
        XCTAssertEqual(internetCalls, 2)
    }

    func testInternetAddressIsAskedOnlyOnceWhenItAnswers() async {
        let prober = ScriptedProber([internetHost: [.responded(status: 204, finalHost: internetHost)]])
        let checker = ConnectivityChecker(prober: prober, vpnIsActive: { false })
        let report = await checker.check(configuration)
        XCTAssertEqual(report.state, .connected)
        let internetCalls = await prober.calls[internetHost]
        XCTAssertEqual(internetCalls, 1)
    }

    // MARK: Report details

    func testReportWhenInternetAnswersSkipsThePortal() async {
        let prober = ScriptedProber([internetHost: [.responded(status: 204, finalHost: internetHost)]])
        let checker = ConnectivityChecker(prober: prober, vpnIsActive: { true })
        let report = await checker.check(configuration)
        XCTAssertEqual(report.internet?.result, .responded(status: 204, finalHost: internetHost))
        XCTAssertEqual(report.internet?.attempt, 1)
        XCTAssertNil(report.portal)
        XCTAssertTrue(report.vpnActive)
    }

    func testReportWhenOfflineKeepsBothAnswers() async {
        let prober = ScriptedProber([:])
        let checker = ConnectivityChecker(prober: prober, vpnIsActive: { false })
        let report = await checker.check(configuration)
        XCTAssertEqual(report.state, .offline(vpnActive: false))
        XCTAssertEqual(report.internet?.attempt, 2)
        XCTAssertEqual(report.internet?.url, configuration.internetURL)
        XCTAssertEqual(report.portal?.result, .unreachable(reason: "no route"))
        XCTAssertFalse(report.vpnActive)
        XCTAssertGreaterThanOrEqual(report.portal?.duration ?? -1, 0)
    }

    func testPortalStaysAvailableWhenInternetFailsTwice() async {
        let prober = ScriptedProber([portalHost: [.responded(status: 200, finalHost: portalHost)]])
        let checker = ConnectivityChecker(prober: prober, vpnIsActive: { false })
        let report = await checker.check(configuration)
        XCTAssertEqual(report.state, .portalAvailable)
    }

    // MARK: Captive portal impersonating the internet address

    func testRedirectToPortalIsNotInternet() async {
        let result = await state([
            internetHost: .responded(status: 200, finalHost: portalHost),
            portalHost: .responded(status: 200, finalHost: portalHost),
        ])
        XCTAssertEqual(result, .portalAvailable)
    }

    func testLoginPageServedInsteadOf204IsNotInternet() async {
        let result = await state([internetHost: .responded(status: 200, finalHost: internetHost)])
        XCTAssertEqual(result, .offline(vpnActive: false))
    }

    func testRejectedCertificateOnInternetAddressIsNotInternet() async {
        let result = await state([internetHost: .tlsRejected])
        XCTAssertEqual(result, .offline(vpnActive: false))
    }

    // MARK: Portal reachability

    func testPortalWithRejectedCertificateStillCounts() async {
        let result = await state([portalHost: .tlsRejected])
        XCTAssertEqual(result, .portalAvailable)
    }

    func testPortalErrorStatusStillCounts() async {
        let result = await state([portalHost: .responded(status: 503, finalHost: portalHost)])
        XCTAssertEqual(result, .portalAvailable)
    }

    // MARK: Custom addresses

    func testPlainPageAcceptsAnySuccessStatusAndSubdomainRedirect() async {
        let custom = CheckConfiguration(internetURL: URL(string: "https://google.com"), portalURL: nil)
        let result = await state(
            ["google.com": .responded(status: 200, finalHost: "www.google.com")],
            configuration: custom
        )
        XCTAssertEqual(result, .connected)
    }

    func testServerErrorOnInternetAddressIsNotInternet() async {
        let custom = CheckConfiguration(internetURL: URL(string: "https://example.com"), portalURL: nil)
        let result = await state(
            ["example.com": .responded(status: 511, finalHost: "example.com")],
            configuration: custom
        )
        XCTAssertEqual(result, .offline(vpnActive: false))
    }

    func testOnlyPortalConfigured() async {
        let custom = CheckConfiguration(internetURL: nil, portalURL: URL(string: "https://secure.etecsa.net:8443"))
        let result = await state([portalHost: .responded(status: 200, finalHost: portalHost)], configuration: custom)
        XCTAssertEqual(result, .portalAvailable)
    }

    // MARK: Helpers

    func testSameSite() {
        XCTAssertTrue(ConnectivityEvaluator.sameSite("www.google.com", "google.com"))
        XCTAssertTrue(ConnectivityEvaluator.sameSite("Google.com", "google.com"))
        XCTAssertFalse(ConnectivityEvaluator.sameSite("notgoogle.com", "google.com"))
        XCTAssertFalse(ConnectivityEvaluator.sameSite(nil, "google.com"))
    }

    func testParseAddress() {
        XCTAssertNil(CheckConfiguration.parseAddress("   "))
        XCTAssertNil(CheckConfiguration.parseAddress("ftp://example.com"))
        XCTAssertEqual(
            CheckConfiguration.parseAddress("google.com")?.absoluteString,
            "https://google.com"
        )
        let portal = CheckConfiguration.parseAddress(" https://secure.etecsa.net:8443 ")
        XCTAssertEqual(portal?.host, "secure.etecsa.net")
        XCTAssertEqual(portal?.port, 8443)
        XCTAssertEqual(CheckConfiguration.parseAddress("http://10.0.0.1/login")?.scheme, "http")
    }

    func testCustomRetryIntervalAcceptsOnlyNumbers() {
        XCTAssertEqual(RetryInterval.parseCustom("45").text, "45")
        XCTAssertEqual(RetryInterval.parseCustom("45").minutes, 45)
        XCTAssertEqual(RetryInterval.parseCustom("4a5 m").text, "45")
        XCTAssertEqual(RetryInterval.parseCustom("-3.5").text, "35")
        XCTAssertEqual(RetryInterval.parseCustom("abc").text, "")
        XCTAssertNil(RetryInterval.parseCustom("abc").minutes)
    }

    func testCustomRetryIntervalLimits() {
        XCTAssertNil(RetryInterval.parseCustom("").minutes)
        XCTAssertNil(RetryInterval.parseCustom("0").minutes)
        XCTAssertEqual(RetryInterval.parseCustom("1").minutes, 1)
        XCTAssertEqual(RetryInterval.parseCustom("1440").minutes, 1440)
        XCTAssertEqual(RetryInterval.parseCustom("5000").text, "1440")
        XCTAssertEqual(RetryInterval.parseCustom("5000").minutes, 1440)
        XCTAssertEqual(RetryInterval.parseCustom("123456").minutes, 1234)
        XCTAssertEqual(RetryInterval.clamped(0), 1)
        XCTAssertEqual(RetryInterval.clamped(99999), 1440)
    }

    func testTunnelInterfaceNames() {
        XCTAssertTrue(VPNDetector.isTunnelName("utun9"))
        XCTAssertTrue(VPNDetector.isTunnelName("ipsec0"))
        XCTAssertTrue(VPNDetector.isTunnelName("ppp0"))
        XCTAssertFalse(VPNDetector.isTunnelName("en0"))
        XCTAssertFalse(VPNDetector.isTunnelName("lo0"))
    }
}
