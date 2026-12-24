import CoreData
import XCTest
@testable import Mina

/// Dad is on for Ada and Mom for Bea. This is Mom's phone, and Dad logs a
/// bottle for each. Which one Today happens to show doesn't matter.
final class TwinPartnerAlertTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func bottle(for baby: Baby, minutesAgo: Double = 1) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-minutesAgo * 60)), to: baby, in: context)
        entry.deviceID = "dads-phone"
        return entry
    }

    func testMomHearsOfTheTwinMomIsOnFor() throws {
        let ada = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        let bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        (ada.onDutyDeviceID, ada.onDutyName) = ("dads-phone", "Dad")
        (bea.onDutyDeviceID, bea.onDutyName) = (Prefs.deviceID, "Mom")
        let entries = [try bottle(for: ada), try bottle(for: bea)]
        for shown in [ada, bea] {
            XCTAssertEqual(PartnerAlerts.news(in: entries, shown: shown, now: now).map { $0.baby?.displayName }, ["Bea"], "with \(shown.displayName) on Today")
        }
    }

    func testOneBabyIsAsBefore() throws {
        let ada = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        let entries = [try bottle(for: ada), try bottle(for: ada, minutesAgo: 91), try logbook.add(EntryDraft(kind: .bottle, startedAt: now), to: ada, in: context)]
        XCTAssertEqual(PartnerAlerts.news(in: entries, shown: ada, now: now), [entries[0]], "not an old one, nor this phone's own")
        ada.onDutyDeviceID = "dads-phone"
        XCTAssertEqual(PartnerAlerts.news(in: entries, shown: ada, now: now), [])
    }
}
