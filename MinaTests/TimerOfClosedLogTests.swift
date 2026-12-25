import CoreData
import XCTest
@testable import Mina

/// Mina keeps two files, one for a log of the parent's own and one for a shared log. When
/// only one opens, whoever is in it stood in for the child on screen, and the timer on the
/// Lock Screen was taken down while she slept on.
final class TimerOfClosedLogTests: XCTestCase {
    private var logbook: Logbook!
    private var bea: Baby!
    private var defaults: UserDefaults!
    private let domain = "TimerOfClosedLogTests"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var policy: CareTimerPolicy { CareTimerPolicy(defaults: defaults, deviceID: Prefs.deviceID) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        defaults = UserDefaults(suiteName: domain)
        policy.setEnabled(true, for: .sleep, now: now.addingTimeInterval(-3600))
        Prefs.selectedBabyID = nil
        Prefs.shownBabyID = nil
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: domain)
        (bea, logbook, defaults) = (nil, nil, nil)
        Prefs.selectedBabyID = nil
        Prefs.shownBabyID = nil
    }

    func testWithHerLogClosedNobodyCanTellWhatRuns() throws {
        Prefs.selectedBabyID = UUID()   // Ada, in the file that didn't open
        XCTAssertNil(policy.running(in: context, logbook: logbook, logOpened: false, now: now), "not that nothing runs")
        XCTAssertEqual(policy.running(in: context, logbook: logbook, logOpened: true, now: now)?.count, 0, "she was removed")
    }

    func testTheOtherFileDoesNotMatterToHers() throws {
        let nap = try logbook.add(EntryDraft(kind: .sleep, startedAt: now.addingTimeInterval(-600)), to: bea, in: context)
        let napID = try XCTUnwrap(nap.id)
        Prefs.selectedBabyID = bea.id
        for opened in [true, false] {
            XCTAssertEqual(policy.running(in: context, logbook: logbook, logOpened: opened, now: now)?.map(\.id), [napID])
        }
    }

    func testWithoutAnyoneInWhatDidOpen() throws {
        context.delete(bea)
        try context.save()
        XCTAssertNil(policy.running(in: context, logbook: logbook, logOpened: false, now: now))
        XCTAssertEqual(policy.running(in: context, logbook: logbook, logOpened: true, now: now)?.count, 0)
    }
}
