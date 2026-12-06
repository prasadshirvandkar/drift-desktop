import Testing
@testable import DriftCore

@Suite struct AddressBarGlassTests {
    @Test func liquidGlassSidebarTakesTheAddressBarWithIt() {
        var s = AppSettings()
        #expect(!s.addressBarShowsGlass)
        s.addressBarGlass = true
        #expect(s.addressBarShowsGlass)
        s.addressBarGlass = false
        s.liquidGlassSidebar = true
        #expect(s.addressBarShowsGlass)
    }
}
