import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// Two babies on one phone: whoever is due first rings first, under her own
/// name, and nothing done for one touches the other's alarm.
@MainActor
final class TwinAlarmTests: XCTestCase {
    /// What iOS would hold.
    private final class Clock {
        var alarms: [UUID: (rings: Date, baby: String)] = [:]
        var isAllowed = true
        var system: AlarmSystem {
            AlarmSystem(held: { Array(self.alarms.keys) }, cancel: { self.alarms[$0] = nil }, schedule: { id, date, baby in
                guard self.isAllowed else { return false }
                self.alarms[id] = (date, FeedAlarmPlan.title(babyName: baby.babyName, backupFor: baby.alarm.onDutyThen ? nil : baby.alarm.partner))
                return true
            })
        }
        var next: [String] { alarms.values.sorted { ($0.rings, $0.baby) < ($1.rings, $1.baby) }.map { "\($0.baby) \(Format.time($0.rings))" } }
    }

    private let clock = Clock()
    private var logbook: Logbook!
    private var mina: Baby!
    private var olivia: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        clear()
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        mina = try logbook.createBaby(name: "Mina", birthDate: at(0, 0).addingTimeInterval(-20 * 86_400), in: context)
        olivia = try logbook.createBaby(name: "Olivia", birthDate: at(0, 0).addingTimeInterval(-20 * 86_400), in: context)
        Prefs.selectedBabyID = mina.id
    }

    override func tearDown() async throws {
        clear()
        mina = nil
        olivia = nil
        logbook = nil
    }

    private func clear() {
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") { Prefs.defaults.removeObject(forKey: key) }
        Prefs.selectedBabyID = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func bottle(_ baby: Baby, _ date: Date) throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: date), to: baby, in: context)
    }

    private func refresh(_ now: Date) async throws {
        let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
        let gone = FeedAlarmSlot.known.filter { id in !babies.contains { $0.babyID == id } }
        await FeedAlarmSlot.sync(babies, forgetting: gone, with: clock.system, settingsChanged: false, now: now)
        FeedAlarmSlot.known = babies.map(\.babyID)
    }

    private func slot(_ baby: Baby) -> FeedAlarmSlot { FeedAlarmSlot(babyID: baby.id!.uuidString) }
    private func rings(_ baby: String, _ hour: Int, _ minute: Int) -> String { "\(baby)'s feed \(Format.time(at(hour, minute)))" }

    func testRenamingChangesOnlyHerFutureAlarm() async throws {
        try bottle(mina, at(0, 30))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 31))
        let other = try XCTUnwrap(slot(olivia).alarmID)
        mina.name = "Ada"
        clock.isAllowed = false
        try await refresh(at(0, 50))
        XCTAssertEqual(clock.next, [rings("Olivia", 3, 0), rings("Mina", 3, 30)])
        clock.isAllowed = true
        try await refresh(at(1, 0))
        XCTAssertEqual(clock.next, [rings("Olivia", 3, 0), rings("Ada", 3, 30)])
        XCTAssertEqual(slot(olivia).alarmID, other)
        let ringing = try XCTUnwrap(slot(mina).alarmID)
        mina.name = "Mina"
        try await refresh(at(3, 31))
        XCTAssertEqual(slot(mina).alarmID, ringing, "iOS can still be ringing or counting down a snooze")
    }

    func testRenamingKeepsALegacySnoozeAfterASmallCorrection() async throws {
        try bottle(mina, at(0, 0))
        let old = UUID()
        clock.alarms[old] = (at(3, 0), "Mina's feed")
        Prefs.defaults.set(old.uuidString, forKey: "feedAlarmID")
        Prefs.defaults.set(at(0, 0), forKey: "feedAlarmArmedForFeed")
        try await refresh(at(1, 0))
        XCTAssertEqual(slot(mina).alarmID, old)
        clock.alarms[old]?.rings = at(3, 10)
        logbook.lastFeed(for: mina, in: context)?.startedAt = at(0, 5)
        mina.name = "Ada"
        try await refresh(at(3, 2))
        XCTAssertEqual(slot(mina).alarmID, old)
        XCTAssertEqual(clock.alarms[old]?.rings, at(3, 10))
    }

    func testEachIsRungForInTurnUnderHerOwnName() async throws {
        try bottle(mina, at(0, 30))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 31))
        XCTAssertEqual(clock.next, [rings("Olivia", 3, 0), rings("Mina", 3, 30)], "Olivia is due first, though Today shows Mina")

        try bottle(olivia, at(2, 50))
        try await refresh(at(2, 55))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 30), rings("Olivia", 5, 50)], "on to the next one due")
    }

    func testStoppingOneLeavesTheOtherEvenMinutesApart() async throws {
        try bottle(mina, at(0, 5))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 10))
        slot(olivia).stop(with: clock.system, now: at(3, 1))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 5)], "with no need for Mina to run first")
        try await refresh(at(3, 2))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 5)], "Olivia's stays stopped until she is fed")

        try bottle(mina, at(3, 6))
        try await refresh(at(3, 7))
        XCTAssertEqual(clock.next, [rings("Mina", 6, 6)])
        XCTAssertNotNil(slot(olivia).dismissedAt, "Mina's bottle doesn't answer for Olivia")
        try bottle(olivia, at(3, 10))
        try await refresh(at(3, 20))
        XCTAssertNil(slot(olivia).dismissedAt)
        XCTAssertEqual(clock.next, [rings("Mina", 6, 6), rings("Olivia", 6, 10)])
    }

    func testTodayAsksAboutTheBabyItShows() async throws {
        try bottle(mina, at(0, 30))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 31))
        slot(olivia).stop(with: clock.system, now: at(3, 1))
        XCTAssertNil(FeedAlarm.unansweredDismissal(lastFeed: at(0, 30)), "Today shows Mina, whose alarm hasn't rung")
        Prefs.selectedBabyID = olivia.id
        XCTAssertEqual(FeedAlarm.unansweredDismissal(lastFeed: at(0, 0)), at(3, 1))
        FeedAlarm.pendingDismissal = nil
        XCTAssertNil(slot(olivia).dismissedAt)
        XCTAssertEqual(clock.next, [rings("Mina", 3, 30)])
    }

    func testEachBabysOwnShiftsApply() async throws {
        olivia.onDutyDeviceID = "kims-phone"
        olivia.onDutyName = "Kim"
        try bottle(mina, at(0, 30))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 31))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 30)])
        olivia.onDutyDeviceID = nil
        olivia.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 120, endMinute: 420)]), encoding: .utf8)
        try await refresh(at(0, 32))
        XCTAssertEqual(clock.next, ["Backup for Kim's shift · Olivia's feed \(Format.time(at(3, 30)))", rings("Mina", 3, 30)], "both at 3:30")
    }

    func testABabyWhoseLogIsGoneRingsNoMore() async throws {
        try bottle(mina, at(0, 30))
        try bottle(olivia, at(0, 0))
        try await refresh(at(0, 31))
        context.delete(olivia)
        try context.save()
        try await refresh(at(0, 40))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 30)])
    }

    // MARK: One baby

    func testTheAlarmSetBeforeTheUpdateIsStillTheSameAlarm() async throws {
        try bottle(mina, at(0, 30))
        let old = UUID()
        clock.alarms = [old: (at(3, 30), "Mina's feed"), UUID(): (at(5, 0), "one 1.1.1 lost track of")]
        Prefs.defaults.set(old.uuidString, forKey: "feedAlarmID")
        Prefs.defaults.set(at(0, 30), forKey: "feedAlarmArmedForFeed")
        try await refresh(at(1, 0))
        XCTAssertEqual(Array(clock.alarms.keys), [old], "neither cancelled nor set twice")
        XCTAssertNil(Prefs.defaults.object(forKey: "feedAlarmID"))

        try bottle(mina, at(3, 0))
        try await refresh(at(3, 1))
        XCTAssertEqual(clock.next, [rings("Mina", 6, 0)])
    }

    func testAnAlarmStoppedBeforeTheUpdateStillAsks() async throws {
        try bottle(mina, at(0, 30))
        Prefs.defaults.set(at(0, 30), forKey: "feedAlarmArmedForFeed")
        Prefs.defaults.set(at(3, 31), forKey: "feedAlarmDismissedAt")
        try await refresh(at(3, 40))
        XCTAssertEqual(FeedAlarm.unansweredDismissal(lastFeed: at(0, 30)), at(3, 31))
        XCTAssertTrue(clock.alarms.isEmpty)
    }

    /// The new version is installed, and nothing has opened it when it rings.
    func testAnOldAlarmStoppedBeforeMinaHasRunIsNotForgotten() async throws {
        try bottle(mina, at(0, 30))
        let old = UUID()
        clock.alarms = [old: (at(3, 30), "Mina's feed")]
        Prefs.defaults.set(old.uuidString, forKey: "feedAlarmID")
        Prefs.defaults.set(at(0, 30), forKey: "feedAlarmArmedForFeed")
        FeedAlarmSlot.ringing(now: at(3, 31)).stop(with: clock.system, now: at(3, 31))
        XCTAssertTrue(clock.alarms.isEmpty)
        XCTAssertEqual(FeedAlarm.unansweredDismissal(lastFeed: at(0, 30)), at(3, 31))
        try await refresh(at(3, 32))
        XCTAssertEqual(FeedAlarm.unansweredDismissal(lastFeed: at(0, 30)), at(3, 31))
        XCTAssertTrue(clock.alarms.isEmpty)
    }

    func testASecondLogOfTheSameBabyIsNotATwin() throws {
        let copy = try logbook.createBaby(name: "mina", birthDate: at(0, 0), in: context)
        let all: [Baby] = [copy, olivia, mina]
        let shared: Set<NSManagedObjectID> = [mina.objectID, olivia.objectID]
        XCTAssertEqual(FeedAlerts.oneLogEach(all, shown: mina, isShared: { shared.contains($0.objectID) }), [mina, olivia])
        XCTAssertEqual(FeedAlerts.oneLogEach(all, shown: olivia, isShared: { shared.contains($0.objectID) }), [olivia, mina])
        XCTAssertEqual(FeedAlerts.oneLogEach(all, shown: copy, isShared: { shared.contains($0.objectID) }), [copy, olivia])
        XCTAssertEqual(FeedAlerts.oneLogEach(all, shown: mina, isShared: { _ in true }).count, 3, "two of one name in one log are two babies")
    }

    func testAlarmsNotAllowedAreTriedAgain() async throws {
        clock.isAllowed = false
        try bottle(mina, at(0, 30))
        try await refresh(at(0, 31))
        XCTAssertTrue(clock.alarms.isEmpty)
        clock.isAllowed = true
        try await refresh(at(1, 0))
        XCTAssertEqual(clock.next, [rings("Mina", 3, 30)])
    }

    // MARK: Reminders

    func testEachHasHerOwnReminder() async throws {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        defer { Prefs.defaults.removeObject(forKey: Reminders.feedKey) }
        for hour in [0, 3, 6, 9] {
            try bottle(mina, at(hour, 30))
            try bottle(olivia, at(hour, 0))
        }
        func reminders(_ now: Date) throws -> [String] {
            try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now)).compactMap { Reminders.feedRequest(for: $0, now: now) }.map { request in
                let after = (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval ?? 0
                return "\(request.content.title) \(Format.time(now.addingTimeInterval(after)))"
            }
        }
        XCTAssertEqual(try reminders(at(9, 31)), ["Mina is probably getting hungry \(Format.time(at(12, 30)))",
                                                  "Olivia is probably getting hungry \(Format.time(at(12, 0)))"])
        olivia.onDutyDeviceID = "kims-phone"
        XCTAssertEqual(try reminders(at(9, 32)), ["Mina is probably getting hungry \(Format.time(at(12, 30)))"], "each has her own shifts")
        olivia.onDutyDeviceID = nil
        XCTAssertEqual(try reminders(at(12, 5)), ["Mina is probably getting hungry \(Format.time(at(12, 30)))"], "Olivia's has been")
    }
}
