import Foundation

/// Arc's red crossed-out lock before the sidebar address (#1737): an http page that leaves this Mac.
public enum InsecureAddress {
    public static func isInsecure(url: String) -> Bool {
        guard let u = URL(string: url), u.scheme?.lowercased() == "http" else { return false }
        return !isLoopback(host: u.host ?? "")
    }

    /// Hosts that never leave this Mac, as Chrome counts them (net::IsLocalhost): localhost and its subdomains,
    /// 127.0.0.0/8 and [::1].
    public static func isLoopback(host raw: String) -> Bool {
        var host = raw.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.hasSuffix(".") { host = String(host.dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") { return true }
        if host == "::1" || host == "0:0:0:0:0:0:0:1" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "127" else { return false }
        return parts.allSatisfy { p in p.count <= 3 && Int(p).map { (0...255).contains($0) } == true }
    }

    public static let symbol = "lock.slash.fill"
    public static let pointSize = 10.0
    /// Where the address starts with the lock before it, from the field's left edge (12 without).
    public static let textLeading = 34.0
    /// Arc's red, sRGB (211, 97, 77).
    public static let red = (r: 211.0 / 255, g: 97.0 / 255, b: 77.0 / 255)
}
