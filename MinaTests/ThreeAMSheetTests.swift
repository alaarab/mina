import CoreData
import XCTest
@testable import Mina

/// The sheets for somebody who sees them for the first time, half asleep.
final class ThreeAMSheetTests: XCTestCase {
    // MARK: "Did she eat?"

    /// "Log it" had only the bottle behind it.
    func testTheQuestionAfterTheAlarmHasBothAnswers() {
        XCTAssertEqual(TodayLog.answers(lastFeed: .nursing), [.nursing, .bottle])
        XCTAssertEqual(TodayLog.answers(lastFeed: .bottle), [.bottle, .nursing])
        XCTAssertEqual(TodayLog.answers(lastFeed: nil), [.bottle, .nursing], "as it was, without a feed in two days")
    }

    // MARK: A number nobody measured

    /// The sheet opened with 98.6, so Save alone wrote down that she had no fever.
    func testATemperatureStartsEmpty() {
        for unit in BodyUnit.allCases {
            let reading = Quantity.temperature(unit), usual = unit.isImperial ? 98.6 : 37
            XCTAssertFalse(reading.takes(0), "nothing to save")
            XCTAssertNil(reading.problem(0), "and nothing wrong yet")
            XCTAssertEqual(reading.nudged(from: 0, to: 0.1), usual, "nobody steps up from 0")
            XCTAssertEqual(reading.nudged(from: usual, to: usual + 0.1), usual + 0.1)
        }
        XCTAssertEqual(Quantity.milk(.ounces).nudged(from: 0, to: 0.5), 0.5)
    }

    // MARK: The stash

    /// Its sheet said neither what is in it nor that pumped milk is counted.
    func testTheStashSaysWhatIsInIt() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now.addingTimeInterval(-40 * 86_400), in: context)
        func line() -> String { EntryInput.stash(ml: logbook.stashBalance(for: baby, in: context), unit: .milliliters) }
        XCTAssertTrue(line().hasPrefix("The stash is empty. "), line())
        for (kind, ml) in [(EntryKind.pumping, 90.0), (.bottle, 60), (.stash, -30)] {
            var draft = EntryDraft(kind: kind)
            draft.amountML = ml
            try logbook.add(draft, to: baby, in: context)
        }
        XCTAssertTrue(line().hasPrefix("In the stash now: 60 ml. What you log under Pump goes in by itself. Bottles don't take any out"), line())
    }

    // MARK: Errors

    /// "The operation couldn't be completed. (Cocoa error 134030.)", with a baby on the arm.
    func testAnErrorSaysWhatToDo() {
        let full = NSError(domain: NSCocoaErrorDomain, code: 256, userInfo: ["NSSQLiteErrorDomain": 13])
        XCTAssertEqual(SaveTrouble.words(for: full), "This phone is out of storage. Free up some space, then try again.")
        let odd = SaveTrouble.words(for: NSError(domain: NSCocoaErrorDomain, code: 134_030))
        XCTAssertTrue(odd.hasPrefix("Mina couldn't write to the log on this phone. Try again."), odd)
        XCTAssertTrue(odd.contains("134030"), "for whoever is asked for help")
        XCTAssertTrue(SaveTrouble.words(for: LogbookError.entryGone).hasPrefix("This entry was deleted on another phone."))
        XCTAssertTrue(SaveTrouble.words(for: LogbookError.entryGone).hasSuffix("log it again."))
    }

    /// Those that say it already stay as they are.
    func testMinasOwnWordsStay() {
        for error in [LogbookError.viewOnly, .notSetUp] { XCTAssertEqual(SaveTrouble.words(for: error), error.errorDescription) }
        XCTAssertEqual(SaveTrouble.words(for: UndoRefusal.changedSince), UndoRefusal.changedSince.errorDescription)
    }
}
