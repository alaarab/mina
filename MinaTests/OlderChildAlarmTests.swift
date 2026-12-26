import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// The feed alarm, turned on for a four-day-old, also rang three hours after her
/// sister of two years had her milk at bedtime. Every night, for both parents.
final class OlderChildAlarmTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var toddler: Baby!
    private var newborn: Baby!
    private let now = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        clear()
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        toddler = try logbook.createBaby(name: "Zayn", birthDate: day(-790), in: context)
        newborn = try logbook.createBaby(name: "Olivia", birthDate: day(-4), in: context)
        for daysAgo in 0..<4 { for hours in [1.0, 6, 11] { try bottle(toddler, now.addingTimeInterval(-Double(daysAgo) * 86_400 - hours * 3600)) } }
        for hours in [0.5, 3.5, 6.5, 9.5] { try bottle(newborn, now.addingTimeInterval(-hours * 3600)) }
    }

    override func tearDown() {
        clear()
        (toddler, newborn, logbook) = (nil, nil, nil)
    }

    private func clear() {
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") || key == "merge.into" { Prefs.defaults.removeObject(forKey: key) }
        Prefs.selectedBabyID = nil
    }

    private func day(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: now))! }
    private func bottle(_ baby: Baby, _ date: Date) throws { try logbook.add(EntryDraft(kind: .bottle, startedAt: date), to: baby, in: context, save: false) }

    private func rings(for baby: Baby, now: Date? = nil) throws -> Bool {
        let all = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now ?? self.now))
        let hers = try XCTUnwrap(all.first { $0.babyID == baby.id?.uuidString }, "still known, or her slot is taken for one of a log that is gone")
        XCTAssertEqual(hers.alarm.due == nil, hers.reminder == nil, "the alarm and the reminder go together")
        return hers.alarm.due != nil
    }

    func testTheNewbornsAlarmIsNotTheToddlers() throws {
        for shown in [newborn, toddler] {
            Prefs.selectedBabyID = shown?.id
            XCTAssertTrue(try rings(for: newborn))
            XCTAssertFalse(try rings(for: toddler))
        }
    }

    func testAParentCanHaveItForEither() throws {
        Prefs.feedAlertChoices = [toddler.id!.uuidString: true, newborn.id!.uuidString: false]
        XCTAssertTrue(try rings(for: toddler))
        XCTAssertFalse(try rings(for: newborn))
    }

    /// Twins, a toddler alone, two past their first birthday: nobody goes without.
    func testOnlyNextToABabyUnderOne() throws {
        toddler.birthDate = day(-300)
        XCTAssertTrue(try rings(for: toddler))
        XCTAssertTrue(try rings(for: newborn))
        toddler.birthDate = day(-790)
        newborn.birthDate = day(-400)
        XCTAssertTrue(try rings(for: toddler))
        XCTAssertTrue(try rings(for: newborn))
        newborn.birthDate = nil
        XCTAssertTrue(try rings(for: toddler), "nobody knows how old she is")
        context.delete(newborn)
        XCTAssertTrue(try rings(for: toddler))
    }

    /// Settings has no switch for an only child: one turned off before would stay off unseen.
    func testTheOnlyOneLeftIsRungFor() throws {
        Prefs.feedAlertChoices = [newborn.id!.uuidString: false]
        XCTAssertFalse(try rings(for: newborn))
        context.delete(toddler)
        XCTAssertTrue(try rings(for: newborn))
    }

    private var alarms: [UUID: Date] = [:]

    @MainActor
    private func reconcile(opened: Bool) async throws -> [String] {
        let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now, logOpened: opened))
        let system = AlarmSystem(held: { Array(self.alarms.keys) }, cancel: { self.alarms[$0] = nil }, schedule: { id, date, _ in
            self.alarms[id] = date
            return true
        })
        let gone = FeedAlarmSlot.gone(from: babies, logOpened: opened)
        await FeedAlarmSlot.sync(babies, forgetting: gone, with: system, settingsChanged: false, logOpened: opened, now: now)
        let reminders = Reminders.requests(for: babies, now: now).set.map(\.identifier)
        FeedAlarmSlot.remember(babies, logOpened: opened)
        return reminders
    }

    @MainActor
    func testTheOnlyChildKeepsBothAlertsWhenAStoreCloses() async throws {
        let before = Reminders.feedRemindersOn
        defer { Reminders.feedRemindersOn = before }
        Reminders.feedRemindersOn = true
        Prefs.feedAlertChoices = [newborn.id!.uuidString: false]
        _ = try await reconcile(opened: true)
        context.delete(toddler)
        try bottle(newborn, now)
        let reminders = try await reconcile(opened: true), armed = alarms
        XCTAssertNil(Prefs.feedAlertChoices[newborn.id!.uuidString])
        XCTAssertEqual(reminders.count, 1)
        XCTAssertEqual(Array(armed.values), [now.addingTimeInterval(3 * 3600)])
        let partial = try await reconcile(opened: false)
        XCTAssertEqual(alarms, armed)
        XCTAssertEqual(partial, reminders)
    }

    @MainActor
    func testAnUnreadableNewbornDoesNotEnableTheToddlersAlarm() async throws {
        _ = try await reconcile(opened: true)
        let armed = alarms
        XCTAssertEqual(Array(armed.values), [now.addingTimeInterval(2.5 * 3600)])
        context.delete(newborn)
        _ = try await reconcile(opened: false)
        XCTAssertEqual(alarms, armed)
        XCTAssertNil(FeedAlarmSlot(babyID: toddler.id!.uuidString).alarmID)
    }

    /// With nobody on, Today promised that both phones ring, also for the one they don't.
    func testTodayPromisesNoAlarmForTheOther() {
        func nobodyOn(_ baby: Baby, on: Bool = true, reminders: Bool = false) -> String {
            ShiftAlarmGap.nobodyOn(isSupported: on, isOn: on, isBlocked: false, remindersOn: reminders, isRefused: false, isForHer: FeedAlerts.wants(baby, among: FeedAlerts.children(shown: baby, logbook: logbook, in: context), now: now))
        }
        XCTAssertEqual(nobodyOn(newborn), "Alarms and alerts go to both phones")
        XCTAssertEqual(nobodyOn(newborn, on: false, reminders: true), "Reminders and alerts go to both phones")
        for text in [nobodyOn(toddler), nobodyOn(toddler, on: false, reminders: true)] { XCTAssertEqual(text, "Alerts go to both phones") }
    }

    /// Nor does a parent with a shift for her find out in the morning.
    func testAShiftForHerIsAskedAbout() {
        func notice(_ baby: Baby, blocked: Bool = false) -> ShiftAlarmGap.Notice? {
            ShiftAlarmGap.onToday(turn: now, now: now, isSupported: true, isOn: true, isBlocked: blocked, remindersOn: true, isForHer: FeedAlerts.wants(baby, among: FeedAlerts.children(shown: baby, logbook: logbook, in: context), now: now),
                                  isQuiet: { _ in false }, dismissed: false, blockedDismissed: false)
        }
        XCTAssertNil(notice(newborn))
        XCTAssertEqual(notice(toddler)?.gap, .off)
        Prefs.feedAlertChoices = [toddler.id!.uuidString: true, newborn.id!.uuidString: false]
        XCTAssertNil(notice(toddler))
        XCTAssertEqual(notice(newborn)?.title(now: now), "Your feed alarm is off")
    }

    /// Under her last feed it read "No alarm yet: too few feeds to go by", for a year of them.
    func testTodaySaysWhyNothingRingsForHer() throws {
        func says(_ baby: Baby, isSupported: Bool = true) throws -> NextAlarm? {
            let hers = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now)?.first { $0.babyID == baby.id?.uuidString })
            return NextAlarm.find(for: hers, held: [], pending: [], isSupported: isSupported, now: now)
        }
        XCTAssertEqual(try says(toddler)?.text, "Feed alarm is off for Zayn on this phone")
        XCTAssertEqual(try says(toddler)?.isOff, true, "so it isn't said twice under \"Nobody's on\"")
        XCTAssertNotEqual(try says(newborn)?.isOff, true)
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        defer { Prefs.defaults.removeObject(forKey: Reminders.feedKey) }
        XCTAssertEqual(try says(toddler, isSupported: false)?.text, "Feed reminder is off for Zayn on this phone")
        Prefs.defaults.removeObject(forKey: Reminders.feedKey)
        FeedAlarm.isOn = false
        XCTAssertEqual(try says(toddler)?.text, "Feed alarm is off on this phone", "for everybody")
    }

    func testTheChoiceMovesWithHerLog() throws {
        let old = toddler.id!, back = UUID()
        Prefs.feedAlertChoices = [old.uuidString: true]
        logbook.rememberPutBack(of: old, as: back)
        XCTAssertEqual(Prefs.feedAlertChoices, [back.uuidString: true])

        toddler.id = back
        let shared = try logbook.createBaby(name: "Zayn", birthDate: day(-790), in: context)
        try logbook.merge(toddler, into: shared, in: context)
        XCTAssertEqual(Prefs.feedAlertChoices, [shared.id!.uuidString: true])
        XCTAssertTrue(try rings(for: shared))
        XCTAssertTrue(try rings(for: newborn))
    }
}
