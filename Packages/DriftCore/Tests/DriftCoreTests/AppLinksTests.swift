import DriftCore
import Foundation
import Testing

struct AppLinksTests {
    @Test(arguments: [("ms-powerpoint", "pptx"), ("ms-word", "docx"), ("ms-excel", "xlsx")])
    func sharePointOpenInApp(scheme: String, ext: String) {
        let document = "https://tenant.sharepoint.com/sites/team/Shared%20Documents/A%20%26%20B/Q%2520.\(ext)?OR=a&CID=b%2Fc&CT=3"
        let escaped = "\(scheme):ofe%7Cu%7C\(document)"
        #expect(SerializedURL.parse("\(scheme):ofe|u|\(document)")?.absoluteString == escaped)
        #expect(SerializedURL.parse(escaped)?.absoluteString == escaped)
    }

    @Test(arguments: [
        ("mailto:a@example.com?subject=[Bug]%20Login&body=A%26B", "mailto:a@example.com?subject=%5BBug%5D%20Login&body=A%26B"),
        ("vscode://file/My%20Project/[slug]/page.ts:9", "vscode://file/My%20Project/%5Bslug%5D/page.ts:9"),
        ("obsidian://open?vault=A%20B&file=[Draft]%2FNote", "obsidian://open?vault=A%20B&file=%5BDraft%5D%2FNote"),
        ("example:one|two:three", "example:one%7Ctwo:three"),
        ("example://open/a%20b#tab|a%2Fb", "example://open/a%20b#tab%7Ca%2Fb"),
    ])
    func appLinksKeepEscapes(address: String, expected: String) {
        #expect(SerializedURL.parse(address)?.absoluteString == expected)
        #expect(SerializedURL.parse(expected)?.absoluteString == expected)
    }

    @Test(arguments: [
        "ms-word://server:xyz/file", "example://bad host/path", "example://bücher.example/a%20b",
        "example://[::1]:8000/path?a=%2F&b=+%2B&c=%252F", "spotify:track:abc123",
    ])
    func appLinksKeepFoundationValidationAndHost(address: String) {
        #expect(SerializedURL.parse(address)?.absoluteString == URL(string: address)?.absoluteString)
    }

    @Test(arguments: [
        // Spotify's "Open in Desktop app" (GitHub #207) and other apps' links.
        ("spotify:album:06CjF89lLSSiVWXujVVtQs", AppLinks.Kind.asksFirst),
        ("SPOTIFY:playlist:1", .asksFirst),
        ("zoommtg://zoom.us/join?confno=1", .asksFirst),
        ("itms-apps://apps.apple.com/app/id1", .asksFirst),
        ("x-apple.systempreferences:com.apple.preference", .asksFirst),
        ("mailto:a@example.com", .opens),
        ("news:comp.lang", .opens),
        // Pages.
        ("https://open.spotify.com/album/1", .page),
        ("http://localhost:3000", .page),
        ("about:blank", .page),
        ("", .page),
        ("blob:https://example.com/1", .page),
        ("data:text/html,hi", .page),
        ("chrome-extension://abc/popup.html", .page),
        ("devtools://devtools/bundled/inspector.html", .page),
        ("web+drift:thing", .page),
        ("/relative/path", .page),
        ("1password:x", .page),
        // Never to an app.
        ("drift://action/closeTab", .refused),
        ("DRIFT:action", .refused),
        ("afp://server/share", .refused),
        ("ms-help://x", .refused),
        // The engines' own, allowed or not: never an app's.
        ("file:///etc/passwd", .page),
        ("javascript:alert(1)", .page),
        ("view-source:https://example.com", .page),
    ])
    func kind(url: String, kind: AppLinks.Kind) {
        #expect(AppLinks.kind(of: url) == kind)
    }
}
