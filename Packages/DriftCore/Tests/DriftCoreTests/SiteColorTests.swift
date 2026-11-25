import DriftCore
import Testing

struct SiteColorTests {
    /// Settings ▸ Tabs ▸ "Tab colour": the open tab's and its toolbar's colour for each source.
    @Test(arguments: [
        // Match the page: its top edge's colour (Amazon's orange) over its theme-color.
        (SiteColorSource.page, "#1E2327", "#FF6A00", "#FF6A00"),
        // Nothing opaque along the top: the theme-color.
        (.page, "#1E2327", "", "#1E2327"),
        (.page, "#1E2327", "nonsense", "#1E2327"),
        // Neither: the plain bar.
        (.page, "", "", ""),
        // The website's theme colour only, whatever the page paints.
        (.themeColor, "#1E2327", "#FF6A00", "#1E2327"),
        (.themeColor, "", "#FF6A00", ""),
        // Off: never a site's colour.
        (.off, "#1E2327", "#FF6A00", ""),
    ])
    func pick(source: SiteColorSource, themeColor: String, pageColor: String, expected: String) {
        #expect(SiteColor.pick(source, themeColor: themeColor, pageColor: pageColor) == expected)
    }
}
