import Foundation
import NetCheckCore

/// Turns a check report into the lines shown under "Details" in the menu
/// (and printed by `NetCheck --check`).
enum CheckDetails {
    static func lines(for report: CheckReport) -> [String] {
        let internet = describe(
            report.internet,
            isConfigured: report.configuration.internetURL != nil
        )
        let portal = describe(
            report.portal,
            isConfigured: report.configuration.portalURL != nil
        )
        return [
            String(localized: "Internet: \(internet)"),
            String(localized: "Portal: \(portal)"),
            report.vpnActive ? String(localized: "VPN: active") : String(localized: "VPN: not active"),
        ]
    }

    private static func describe(_ record: ProbeRecord?, isConfigured: Bool) -> String {
        guard isConfigured else { return String(localized: "no address set") }
        // Only the portal can be configured and still have no record:
        // it is not waited for once the internet address has answered.
        guard let record else { return String(localized: "not needed, internet answered") }

        var parts = [outcome(of: record.result), duration(record.duration)]
        if record.attempt > 1 {
            parts.append(String(localized: "second attempt"))
        }
        return parts.joined(separator: " · ")
    }

    private static func outcome(of result: ProbeResult) -> String {
        switch result {
        case let .responded(status, _):
            return "HTTP \(status)"
        case .tlsRejected:
            return String(localized: "answered, certificate rejected")
        case let .unreachable(reason):
            let trimmed = reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            return String(localized: "no response (\(trimmed))")
        }
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 {
            return "\(Int((seconds * 1000).rounded())) ms"
        }
        return seconds.formatted(.number.precision(.fractionLength(1))) + " s"
    }
}
