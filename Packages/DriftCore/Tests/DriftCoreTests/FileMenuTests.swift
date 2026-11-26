import DriftCore
import Testing

/// The File menu has Arc's sections and rows: Share… at the head of the last one, Close Tab only while a tab is selected (GitHub #279, Arc 1.172.1).
struct FileMenuTests {
    @Test(.bug("https://github.com/prasadshirvandkar/drift-desktop/issues/279"), arguments: [true, false])
    func arcSections(tabSelected: Bool) {
        #expect(FileMenu.shown(tabSelected: tabSelected) == [
            ["newTab", "newWindow", "newBlankWindow", "newIncognitoWindow", "reopenClosedTab"],
            ["editURL"],
            ["newProfile"],
            tabSelected ? ["closeWindow", "closeTab"] : ["closeWindow"],
            ["share", "savePageAs", "installSiteApp", "print"],
        ])
    }

    @Test func spaceAndFolderLiveElsewhere() {
        // Arc: Spaces ▸ New Space…, Tabs ▸ New Folder….
        #expect(!FileMenu.sections.joined().contains("newSpace"))
        #expect(!FileMenu.sections.joined().contains("newFolder"))
    }
}
