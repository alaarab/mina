import CoreData
import XCTest
@testable import Mina

/// A shortcut made for Olivia, whose parents have stopped sharing her log with
/// this phone. Emma's is still here, and is the one picked in Mina.
final class GoneBabyShortcutTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    @MainActor
    func testItDoesNotLogForTheOtherBaby() async throws {
        let emma = try logbook.createBaby(name: "Emma", birthDate: .now, in: context), olivia = UUID()
        let here = [try XCTUnwrap(emma.id)]
        // What iOS makes of the shortcut's baby just before it runs.
        let chosen = BabyQuery.entities(for: [olivia], among: [emma], logbook: logbook).first
        do {
            let id = try BabyChoice.pick(chosen?.id, from: here, selected: emma.id, logOpened: true)
            let name = try await logbook.perform(babyID: id) { _, baby in baby.displayName }
            XCTFail("logged for \(name)")
        } catch LogbookError.logGone {}
        // The same while her log only couldn't be opened yet.
        XCTAssertThrowsError(try BabyChoice.pick(chosen?.id, from: here, selected: emma.id, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
    }

    func testABabyWhoIsHereKeepsHerName() throws {
        let emma = try logbook.createBaby(name: "Emma", birthDate: .now, in: context)
        let entities = BabyQuery.entities(for: [try XCTUnwrap(emma.id), UUID()], among: [emma], logbook: logbook)
        XCTAssertEqual(entities.map(\.name), ["Emma", "A baby no longer in Mina"])
    }
}
