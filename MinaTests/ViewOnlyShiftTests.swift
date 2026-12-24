import CoreData
import XCTest
@testable import Mina

/// A partner who can only view the shared log can't change who is on: Core
/// Data would take it, and the other phone would never hear.
final class ViewOnlyShiftTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let refuse: Shifts.AccessCheck = { _ in throw LogbookError.viewOnly }
    private let fed = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: fed, in: context)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context)
    }

    override func tearDown() {
        for key in [FeedAlarm.onKey, FeedAlarm.gapKey] { Prefs.defaults.removeObject(forKey: key) }
        baby = nil
        logbook = nil
    }

    private func step() throws -> FeedAlarmPlan.Step {
        let now = fed.addingTimeInterval(3600)
        let armed = FeedAlarmPlan.Armed(feed: fed, ringsAt: fed.addingTimeInterval(3 * 3600), isScheduled: true)
        return FeedAlarmPlan.step(for: try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now)).alarm, armed: armed, now: now)
    }

    private func assertRefused(_ change: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try change(), line: line) { XCTAssertEqual($0 as? LogbookError, .viewOnly, line: line) }
        XCTAssertFalse(context.hasChanges, "or the next save would take it along", line: line)
    }

    func testTakingOverIsRefusedAndNobodyIsOn() throws {
        assertRefused { try Shifts.takeOver(baby, in: context, checking: refuse) }
        XCTAssertNil(baby.onDutyDeviceID)
        XCTAssertEqual(try step(), .keep)
    }

    func testARefusedHandoverLeavesThisPhonesAlarmSet() throws {
        try Shifts.takeOver(baby, in: context)
        assertRefused { try Shifts.handOff(baby, in: context, checking: refuse) }
        XCTAssertEqual(baby.onDutyDeviceID, Prefs.deviceID)
        XCTAssertEqual(try step(), .keep)
    }

    func testTheScheduleIsRefusedAndNotRepairedOnThisPhoneAlone() throws {
        let block = ShiftBlock(name: "Kiley", deviceID: nil, startMinute: 0, endMinute: 0)
        assertRefused { try Shifts.save([block], to: baby, in: context, checking: refuse) }
        XCTAssertTrue(Shifts.blocks(for: baby).isEmpty)
        XCTAssertEqual(try step(), .keep)

        var kileys = EntryDraft(kind: .diaper)
        kileys.loggedBy = "Kiley"
        try logbook.add(kileys, to: baby, in: context).deviceID = "kileys-phone"
        baby.shiftsJSON = String(data: try JSONEncoder().encode([block]), encoding: .utf8)
        try context.save()
        assertRefused { try Shifts.repairOwners(for: baby, in: context, checking: refuse) }
        XCTAssertNil(Shifts.blocks(for: baby).first?.deviceID)
    }
}
