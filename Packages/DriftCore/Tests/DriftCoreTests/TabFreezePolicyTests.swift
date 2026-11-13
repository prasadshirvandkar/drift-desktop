import DriftCore
import Testing

struct TabFreezePolicyTests {
    @Test func batteryRestsSooner() {
        #expect(TabFreezePolicy.delay(.pluggedIn) == 30 * 60)
        #expect(TabFreezePolicy.delay(.init(onBattery: true, lowPowerMode: false)) == 5 * 60)
        #expect(TabFreezePolicy.delay(.init(onBattery: false, lowPowerMode: true)) == 5 * 60)
        #expect(TabFreezePolicy.protectedRecentTabs(.pluggedIn) == 10)
        #expect(TabFreezePolicy.protectedRecentTabs(.init(onBattery: true, lowPowerMode: false)) == 5)
    }

    @Test(arguments: [
        ("https://mail.google.com/mail/u/0/#inbox", true),
        ("https://app.slack.com/client/T1/C1", true),
        ("https://acme.slack.com/archives/C1", true),
        ("https://discord.com/channels/1/2", true),
        ("https://discord.com/download", false),
        ("https://www.icloud.com/mail/", true),
        ("https://www.icloud.com/photos/", false),
        ("https://web.whatsapp.com/", true),
        ("https://www.instagram.com/direct/inbox/", true),
        ("https://www.instagram.com/", false),
        ("https://news.google.com/", false),
        ("https://www.youtube.com/watch?v=1", false),
        ("not a url", false),
    ])
    func connected(_ url: String, _ expected: Bool) {
        #expect(TabFreezePolicy.staysConnected(url) == expected)
    }
}
