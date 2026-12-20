import Foundation

/// What happened when one address was probed.
public enum ProbeResult: Equatable, Sendable, CustomStringConvertible {
    /// An HTTP response arrived. `finalHost` is the host after following redirects.
    case responded(status: Int, finalHost: String?)
    /// A server answered but its TLS certificate was rejected.
    /// This still proves that something is listening at the address.
    case tlsRejected
    /// Nothing answered (timeout, DNS failure, no route, connection refused...).
    case unreachable(reason: String)

    public var description: String {
        switch self {
        case let .responded(status, finalHost):
            return "HTTP \(status) from \(finalHost ?? "unknown host")"
        case .tlsRejected:
            return "server answered, TLS certificate rejected"
        case let .unreachable(reason):
            return "unreachable (\(reason))"
        }
    }
}

public protocol Probing: Sendable {
    func probe(_ url: URL) async -> ProbeResult
}

/// Probes an address with a plain GET and stops as soon as the response headers arrive.
public struct URLSessionProber: Probing {
    public var timeout: TimeInterval

    public init(timeout: TimeInterval = 6) {
        self.timeout = timeout
    }

    private static let certificateErrors: Set<URLError.Code> = [
        .serverCertificateUntrusted,
        .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot,
        .serverCertificateNotYetValid,
        .clientCertificateRequired,
        .clientCertificateRejected,
    ]

    public func probe(_ url: URL) async -> ProbeResult {
        // A fresh session per probe: no cache, no cookies, no reused connections
        // that could make a dead link look alive.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        do {
            let (bytes, response) = try await session.bytes(for: request)
            bytes.task.cancel() // headers are enough; skip the body
            guard let http = response as? HTTPURLResponse else {
                return .unreachable(reason: "not an HTTP response")
            }
            return .responded(status: http.statusCode, finalHost: http.url?.host)
        } catch let error as URLError {
            if Self.certificateErrors.contains(error.code) { return .tlsRejected }
            return .unreachable(reason: error.localizedDescription)
        } catch {
            return .unreachable(reason: error.localizedDescription)
        }
    }
}
