import CoreData
import XCTest
@testable import Mina

/// With two children every widget says whose the time is, in very little room.
final class ShortNameTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func short(_ names: String...) throws -> [String?] {
        setUp()
        let babies = try names.map { try logbook.createBaby(name: $0, birthDate: .now, in: context) }
        return babies.map { logbook.shortNameToShow(for: $0, in: context) }
    }

    func testALongNameIsCutAndAShortOneIsNot() throws {
        XCTAssertEqual(try short("Alexandra-Rose", "Olivia"), ["Alexa", "Olivia"])
        XCTAssertEqual(try short("Anna Maria", "Mary-Jane"), ["Anna", "Mary"], "no space or hyphen at the end")
        XCTAssertEqual(try short("Alexandra-Rose"), [nil], "there is only one")
    }

    /// The circle and the line above the clock said "Alexa" for both.
    func testTwoThatBeginTheSameAreToldApart() throws {
        XCTAssertEqual(try short("Alexandra", "Alexander"), ["Alexandra", "Alexander"])
        XCTAssertEqual(try short("Anna Maria", "anna sophia"), ["Anna Maria", "anna sophia"])
        XCTAssertEqual(try short("Olivia", "Olivier"), ["Olivia", "Olivier"])
        XCTAssertEqual(try short("Alexandra", "Emma", "Christopher"), ["Alexa", "Emma", "Chris"])
    }
}
