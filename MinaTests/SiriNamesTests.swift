import XCTest
@testable import Mina

/// Every launch had iOS read all of Mina's Siri phrases again, thousands with their
/// amounts and weights, although the children were the same.
final class SiriNamesTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let olivia = SiriNames.Child(id: UUID(), name: "Olivia"), noah = SiriNames.Child(id: UUID(), name: "Noah")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() { try? FileManager.default.removeItem(at: file) }

    /// One launch, or one change while Mina is open: was Siri told?
    private func isTold(_ children: [SiriNames.Child], version: String = "26", after days: Double = 0) -> Bool {
        var told = 0
        SiriNames(file: file, version: version).tell(children, now: start.addingTimeInterval(days * 86_400)) { told += 1 }
        XCTAssertLessThanOrEqual(told, 1)
        return told == 1
    }

    func testTheNextLaunchTellsNothingAgain() {
        XCTAssertTrue(isTold([olivia]))
        XCTAssertFalse(isTold([olivia]))
        XCTAssertFalse(isTold([olivia], after: 6.9))
    }

    func testAChildAddedRenamedOrRemovedIsTold() {
        XCTAssertTrue(isTold([olivia]))
        XCTAssertTrue(isTold([olivia, noah]))
        XCTAssertTrue(isTold([olivia, .init(id: noah.id, name: "Noah James")]))
        XCTAssertTrue(isTold([olivia]))
        XCTAssertFalse(isTold([olivia]))
    }

    /// Siri keeps the child's id with the name, and would log for one that is gone.
    func testAnotherChildOfTheSameNameIsTold() {
        XCTAssertTrue(isTold([olivia]))
        XCTAssertTrue(isTold([.init(id: UUID(), name: "Olivia")]))
    }

    func testAnUpdateAndAWeekAreTold() {
        XCTAssertTrue(isTold([olivia]))
        XCTAssertTrue(isTold([olivia], version: "27"))
        XCTAssertFalse(isTold([olivia], version: "27", after: 1))
        XCTAssertTrue(isTold([olivia], version: "27", after: 7))
    }

    func testAClockSetBackIsTold() {
        XCTAssertTrue(isTold([olivia], after: 3))
        XCTAssertTrue(isTold([olivia]))
    }

    func testANoteThatCannotBeReadIsTold() throws {
        try Data("?".utf8).write(to: file)
        XCTAssertTrue(isTold([olivia]))
        XCTAssertFalse(isTold([olivia]))
    }
}
