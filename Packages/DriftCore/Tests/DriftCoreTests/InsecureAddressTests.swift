import DriftCore
import Testing

struct InsecureAddressTests {
    /// An http page off this Mac reads behind Arc's red crossed-out lock; this Mac's own http addresses, https and
    /// files don't (#1737).
    @Test func anHttpPageOffThisMacIsInsecure() {
        #expect(InsecureAddress.isInsecure(url: "http://neverssl.com/"))
        for url in ["https://example.com/", "http://localhost:3000/", "http://127.0.0.1:8080/x", "http://[::1]/",
                    "http://app.localhost/", "file:///tmp/a.html", ""] {
            #expect(!InsecureAddress.isInsecure(url: url), "\(url)")
        }
        #expect(!InsecureAddress.isLoopback(host: "127.0.0.256"))
    }
}
