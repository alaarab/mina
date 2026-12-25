import CoreData
import XCTest
@testable import Mina

/// "Mina ate 8 ounces" on a phone that is full. Siri said that it wasn't saved, and the
/// next bottle started at 8 oz all the same.
final class SiriBottleNotSavedTests: XCTestCase {
    private final class FullContext: NSManagedObjectContext, @unchecked Sendable {
        var isFull = false
        override func save() throws {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try super.save()
        }
    }

    override func tearDown() { Prefs.defaults.removeObject(forKey: Prefs.lastBottleKey) }

    func testOnlyASavedBottleIsRemembered() throws {
        let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence)
        let context = FullContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        Prefs.rememberBottle(ml: 90)
        context.isFull = true
        XCTAssertThrowsError(try LogBottleIntent.record(milliliters: 240, for: baby, in: context, logbook: logbook))
        XCTAssertEqual(Prefs.lastBottleML, 90)
        context.isFull = false
        XCTAssertEqual(try LogBottleIntent.record(milliliters: 120, for: baby, in: context, logbook: logbook).amountML, 120)
        XCTAssertEqual(Prefs.lastBottleML, 120)
    }
}
