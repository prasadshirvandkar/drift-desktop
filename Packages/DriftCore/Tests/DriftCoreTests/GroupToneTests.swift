import XCTest
@testable import DriftCore

final class GroupToneTests: XCTestCase {
    func testSameNameKeepsItsColor() {
        XCTAssertEqual(GroupTone.color(name: "Pull requests"), GroupTone.color(name: "Pull requests"))
    }

    func testOneSiteUsesTheHostColor() {
        XCTAssertEqual(GroupTone.color(name: "Code", hosts: ["github.com", "github.com"]), "#24292f")
    }

    func testMixedSitesUseTheName() {
        let mixed = GroupTone.color(name: "Reading", hosts: ["github.com", "nytimes.com"])
        XCTAssertEqual(mixed, GroupTone.color(name: "Reading"))
        XCTAssertTrue(GroupTone.palette.contains(mixed))
    }
}
