import Foundation

/// Turns raw probe results into a `ConnectionState`. Pure, so it is easy to test.
public enum ConnectivityEvaluator {
    /// The internet address counts only when the answer really comes from that site.
    /// A captive portal answering on its behalf (a redirect to another host, or a
    /// login page served instead of an empty 204) must not look like internet access.
    public static func internetIsReachable(_ result: ProbeResult?, requested: URL?) -> Bool {
        guard let requested, case let .responded(status, finalHost)? = result else { return false }
        if requested.path.hasSuffix("generate_204") {
            guard status == 204 else { return false }
        } else {
            guard (200..<300).contains(status) else { return false }
        }
        return sameSite(finalHost, requested.host)
    }

    /// The portal address counts as soon as anything answers there, whatever the
    /// status code and even if its certificate is rejected.
    public static func portalIsReachable(_ result: ProbeResult?) -> Bool {
        switch result {
        case .responded, .tlsRejected: return true
        case .unreachable, nil: return false
        }
    }

    /// True when both hosts are the same or one is a subdomain of the other
    /// (`google.com` redirecting to `www.google.com` is still the same site).
    static func sameSite(_ first: String?, _ second: String?) -> Bool {
        guard let a = first?.lowercased(), let b = second?.lowercased(), !a.isEmpty, !b.isEmpty else {
            return false
        }
        return a == b || a.hasSuffix("." + b) || b.hasSuffix("." + a)
    }

    /// The internet answer wins over the portal answer: behind a VPN the portal is
    /// usually unreachable even though the machine is online.
    public static func state(
        internet: ProbeResult?,
        portal: ProbeResult?,
        configuration: CheckConfiguration,
        vpnActive: @autoclosure () -> Bool
    ) -> ConnectionState {
        if internetIsReachable(internet, requested: configuration.internetURL) { return .connected }
        if portalIsReachable(portal) { return .portalAvailable }
        return .offline(vpnActive: vpnActive())
    }
}

/// What one address answered and how long it took.
public struct ProbeRecord: Equatable, Sendable {
    public let url: URL
    public let result: ProbeResult
    /// Seconds the attempt took.
    public let duration: TimeInterval
    /// 1 for a first-time answer, 2 when the address had to be asked again.
    public let attempt: Int
}

/// The state plus what each address answered, for diagnostics.
/// A record is `nil` when its address is not configured, or (for the portal) when
/// the internet address had already answered and the portal was not waited for.
public struct CheckReport: Equatable, Sendable {
    public let state: ConnectionState
    public let configuration: CheckConfiguration
    public let internet: ProbeRecord?
    public let portal: ProbeRecord?
    public let vpnActive: Bool
}

/// Runs one check: probes both addresses at the same time and evaluates the answers.
public struct ConnectivityChecker: Sendable {
    private let prober: any Probing
    private let vpnIsActive: @Sendable () -> Bool

    public init(
        prober: any Probing = URLSessionProber(),
        vpnIsActive: @escaping @Sendable () -> Bool = { VPNDetector.isTunnelActive() }
    ) {
        self.prober = prober
        self.vpnIsActive = vpnIsActive
    }

    public func check(_ configuration: CheckConfiguration) async -> CheckReport {
        async let portalProbe = probe(configuration.portalURL)
        var internet = await probe(configuration.internetURL)

        // The internet answer wins, so there is no point in waiting for the portal
        // (behind a VPN it would only run into its timeout). Leaving the scope
        // cancels the portal probe.
        if ConnectivityEvaluator.internetIsReachable(internet?.result, requested: configuration.internetURL) {
            return CheckReport(
                state: .connected,
                configuration: configuration,
                internet: internet,
                portal: nil,
                vpnActive: vpnIsActive()
            )
        }

        let portal = await portalProbe

        // "Not connected" is what alarms the user, so one hiccup must not be enough
        // to claim it: ask the internet address a second time before giving up.
        if let secondTry = await probe(configuration.internetURL, attempt: 2) {
            internet = secondTry
        }

        let vpnActive = vpnIsActive()
        let state = ConnectivityEvaluator.state(
            internet: internet?.result,
            portal: portal?.result,
            configuration: configuration,
            vpnActive: vpnActive
        )
        return CheckReport(
            state: state,
            configuration: configuration,
            internet: internet,
            portal: portal,
            vpnActive: vpnActive
        )
    }

    private func probe(_ url: URL?, attempt: Int = 1) async -> ProbeRecord? {
        guard let url else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        let result = await prober.probe(url)
        let elapsed = start.duration(to: clock.now)
        let seconds = TimeInterval(elapsed.components.seconds)
            + TimeInterval(elapsed.components.attoseconds) / 1e18
        return ProbeRecord(url: url, result: result, duration: seconds, attempt: attempt)
    }
}
