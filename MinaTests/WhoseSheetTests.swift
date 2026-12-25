import CoreData
import XCTest
@testable import Mina

/// Two children, one phone, still on the one it was on yesterday. A dose goes into
/// her log, and what is said about a fever goes by her age.
final class WhoseSheetTests: XCTestCase {
    func testASheetSaysWhoseLogItIsForWithTwoChildren() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let mia = try logbook.createBaby(name: "Mia", birthDate: .now, in: context)
        XCTAssertEqual(mia.title(logging: EntryKind.medicine.title, of: 2), "Medicine for Mia")
        XCTAssertEqual(mia.title(logging: "Edit temperature", of: 3), "Edit temperature for Mia")
        for kind in EntryKind.allCases { XCTAssertEqual(mia.title(logging: kind.title, of: 1), kind.title, "with one child nothing changes") }
    }

    /// Why it matters: the same reading, and the wrong child's sheet.
    func testAFeverIsAnotherCallForHerSister() {
        let now = Date.now, newborn = now.addingTimeInterval(-20 * 86_400), toddler = now.addingTimeInterval(-700 * 86_400)
        XCTAssertNotEqual(TemperatureAdvice.text(typed: 101, birthDate: newborn, on: now), TemperatureAdvice.text(typed: 101, birthDate: toddler, on: now))
    }
}
