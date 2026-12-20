import Darwin

/// Detects whether a VPN tunnel is currently up.
///
/// macOS always keeps a few `utun` interfaces around for system services, but those
/// only carry IPv6 link-local addresses. A tunnel interface that is up, running and
/// has an IPv4 address is a VPN in practice (WireGuard, OpenVPN, IKEv2, PPP...).
public enum VPNDetector {
    static let tunnelPrefixes = ["utun", "ipsec", "ppp", "tun", "tap"]

    static func isTunnelName(_ name: String) -> Bool {
        tunnelPrefixes.contains { name.hasPrefix($0) }
    }

    public static func isTunnelActive() -> Bool {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return false }
        defer { freeifaddrs(head) }

        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET)
            else { continue }
            if isTunnelName(String(cString: entry.pointee.ifa_name)) { return true }
        }
        return false
    }
}
