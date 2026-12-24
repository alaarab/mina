import CoreData
import XCTest
@testable import Mina

final class PartnerAlertTextTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil; Prefs.lastNursingSide = nil }

    private func entry(_ kind: EntryKind, for baby: Baby, at start: Date, by name: String = "Kiley", _ change: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.loggedBy = name
        change(&draft)
        return try logbook.add(draft, to: baby, in: context)
    }

    func testARunningNursingTimerIsNotReportedAsDone() throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        let running = try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-120), in: context)
        running.loggedBy = "Kiley"
        let started = PartnerAlerts.message(for: running, unit: .ounces, now: now)
        XCTAssertEqual(started.title, "Kiley is feeding Mina")
        XCTAssertEqual(started.body, "Started nursing on the left at \(Format.time(now.addingTimeInterval(-120)))")

        let done = try entry(.nursing, for: baby, at: now.addingTimeInterval(-840)) { $0.side = .both; $0.endedAt = self.now }
        XCTAssertEqual(PartnerAlerts.message(for: done, unit: .ounces, now: now).body, "Nursed on both sides for 14m at \(Format.time(now.addingTimeInterval(-840)))")
    }

    func testASummaryNamesEachTwinAndEachPerson() throws {
        let mina = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
        let entries = [
            try entry(.bottle, for: mina, at: now.addingTimeInterval(-300)) { $0.amountML = 120 },
            try entry(.bottle, for: olivia, at: now, by: "Grandma") { $0.amountML = 90 },
        ]
        let summary = PartnerAlerts.summary(for: entries, unit: .milliliters)
        XCTAssertEqual(summary.title, "Grandma and Kiley logged 2 things for Olivia and Mina")
        XCTAssertEqual(summary.body, "Olivia bottle · 90 ml, Mina bottle · 120 ml")
        XCTAssertEqual(PartnerAlerts.summary(for: [entries[0], entries[0]], unit: .milliliters).title, "Kiley logged 2 things for Mina")
    }

    func testALongNapLoggedAfterwardsIsNews() throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        let nap = try entry(.sleep, for: baby, at: now.addingTimeInterval(-125 * 60)) { $0.endedAt = self.now.addingTimeInterval(-5 * 60) }
        XCTAssertTrue(PartnerAlerts.isRecent(nap, now: now))
        XCTAssertFalse(PartnerAlerts.isRecent(nap, now: now.addingTimeInterval(PartnerAlerts.alertWindow)), "an iCloud catch-up stays silent")
        let bottle = try entry(.bottle, for: baby, at: now.addingTimeInterval(-91 * 60))
        XCTAssertFalse(PartnerAlerts.isRecent(bottle, now: now))
        let ahead = try entry(.bottle, for: baby, at: now.addingTimeInterval(3600))
        XCTAssertFalse(PartnerAlerts.isRecent(ahead, now: now))
    }
}
