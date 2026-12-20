import Foundation

/// The outcome of one connectivity check.
public enum ConnectionState: Equatable, Sendable {
    /// The internet address responded: the machine is online.
    case connected
    /// Only the portal address responded: signing in to the portal is possible.
    case portalAvailable
    /// Neither address responded. `vpnActive` tells whether a VPN tunnel was up,
    /// in which case the VPN may be hiding a portal that is otherwise reachable.
    case offline(vpnActive: Bool)

    public var isOffline: Bool {
        if case .offline = self { return true }
        return false
    }
}

/// The two addresses a check runs against. Either one may be left out.
public struct CheckConfiguration: Equatable, Sendable {
    /// Address that proves real internet access (for example a `generate_204` endpoint).
    public var internetURL: URL?
    /// Address of the captive portal; reachable only while the portal can be used.
    public var portalURL: URL?

    public init(internetURL: URL?, portalURL: URL?) {
        self.internetURL = internetURL
        self.portalURL = portalURL
    }

    public var isEmpty: Bool { internetURL == nil && portalURL == nil }

    /// Turns user input into a usable address.
    /// Accepts `http` and `https` only; a missing scheme defaults to `https`.
    public static func parseAddress(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }
}
