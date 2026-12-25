import CoreData
import XCTest
@testable import Mina

/// The balance is summed by the store, not in Swift, so what it counts is
/// spelled out here.
final class StashBalanceTests: XCTestCase {
    func testOnlyThisBabysMilkCounts() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let twin = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        XCTAssertEqual(logbook.stashBalance(for: baby, in: context), 0, "nothing logged yet")

        @discardableResult
        func log(_ kind: EntryKind, _ ml: Double, for baby: Baby) throws -> LogEntry {
            var draft = EntryDraft(kind: kind)
            draft.amountML = ml
            return try logbook.add(draft, to: baby, in: context)
        }
        try log(.pumping, 100, for: baby)
        try log(.pumping, 0, for: baby)
        let added = try log(.stash, 50.5, for: baby)
        try log(.stash, -20, for: baby)
        try log(.bottle, 90, for: baby)
        try log(.pumping, 500, for: twin)
        XCTAssertEqual(logbook.stashBalance(for: baby, in: context), 130.5, accuracy: 0.001)

        added.amountML = 60
        try context.save()
        XCTAssertEqual(logbook.stashBalance(for: baby, in: context), 140, accuracy: 0.001)
        try logbook.delete(added, in: context)
        XCTAssertEqual(logbook.stashBalance(for: baby, in: context), 80, accuracy: 0.001)
    }
}
