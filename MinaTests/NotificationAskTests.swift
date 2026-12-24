import CoreData
import XCTest
@testable import Mina

/// iOS asks about notifications once, so when Mina brings it up matters: not
/// before a parent can know what it is for, and never too late for a reminder.
final class NotificationAskTests: XCTestCase {
    private let keys = [Reminders.feedKey, CareSchedule.remindersKey, Prefs.partnerAlertsKey, WeeklyDigest.onKey]
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: date(2026, 5, 1), in: context)
    }

    override func tearDown() {
        clear()
        baby = nil
        logbook = nil
    }

    private func clear() { keys.forEach(Prefs.defaults.removeObject) }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func reason(hasPartner: Bool = false, hasWeek: Bool = false, hour: Int = 10) -> NotificationAsk.Reason? {
        NotificationAsk.reason(hasPartner: hasPartner, hasWeek: hasWeek, now: date(2026, 5, 6, hour: hour), calendar: calendar)
    }

    /// Four feeds on each of these days in May 2026; the 3rd is a Sunday.
    private func feed(_ days: ClosedRange<Int>) throws {
        for day in days {
            for hour in [2, 8, 14, 20] {
                var draft = EntryDraft(kind: .bottle, startedAt: date(2026, 5, day, hour: hour))
                draft.amountML = 60
                try logbook.add(draft, to: baby, in: context)
            }
        }
    }

    private func hasWeek(on day: Int) -> Bool {
        NotificationAsk.hasWeek(in: context, logbook: logbook, now: date(2026, 5, day), calendar: calendar)
    }

    func testNobodyIsAskedRightAfterStart() {
        XCTAssertNil(reason())
        XCTAssertFalse(hasWeek(on: 3))
    }

    /// Without AlarmKit the reminder is all that wakes them. Whatever else is off
    /// and whatever the hour, a phone that relies on it is asked.
    func testAPhoneWithAReminderOnIsAlwaysAsked() {
        for key in [Prefs.partnerAlertsKey, WeeklyDigest.onKey] { Prefs.defaults.set(false, forKey: key) }
        for key in [Reminders.feedKey, CareSchedule.remindersKey] {
            Prefs.defaults.set(true, forKey: key)
            for hour in 0..<24 { XCTAssertEqual(reason(hour: hour), .reminder, "\(key) at \(hour)") }
            XCTAssertEqual(reason(hasPartner: true, hasWeek: true), .reminder)
            Prefs.defaults.removeObject(forKey: key)
        }
        XCTAssertNil(reason(hasPartner: true, hasWeek: true), "nothing is on that would notify")
    }

    func testASharedLogAsksForThePartnersAlerts() {
        XCTAssertEqual(reason(hasPartner: true), .partner)
        XCTAssertEqual(reason(hasPartner: true, hasWeek: true, hour: 3), .partner)
        Prefs.defaults.set(false, forKey: Prefs.partnerAlertsKey)
        XCTAssertNil(reason(hasPartner: true))
        XCTAssertEqual(reason(hasPartner: true, hasWeek: true), .digest)
    }

    func testAParentWhoLogsAloneIsAskedByDayOnceThereIsAWeekToSumUp() {
        XCTAssertEqual(reason(hasWeek: true), .digest)
        for hour in [22, 23, 0, 3, 5] { XCTAssertNil(reason(hasWeek: true, hour: hour), "at \(hour)") }
        XCTAssertEqual(reason(hasWeek: true, hour: 6), .digest)
        Prefs.defaults.set(false, forKey: WeeklyDigest.onKey)
        XCTAssertNil(reason(hasWeek: true))
    }

    /// Asked in time for the Sunday whose digest has daily numbers, not after it.
    func testAWeekIsWorthSummingUpAfterThreeFullDays() throws {
        try feed(4...5)
        XCTAssertFalse(hasWeek(on: 6))
        try feed(6...7)
        XCTAssertTrue(hasWeek(on: 8), "Friday, before the digest of Sunday the 10th")
        let sunday = WeeklyDigest.nextFireDate(after: date(2026, 5, 8), calendar: calendar)
        let digest = WeeklyDigest.message(for: WeeklyDigest.weeks(until: sunday, in: context, logbook: logbook, now: date(2026, 5, 8), calendar: calendar), unit: .milliliters)
        XCTAssertTrue(try XCTUnwrap(digest).body.contains("a day by bottle"), digest?.body ?? "")
    }

    func testAnOldLogNobodyUsesAnyMoreDoesNotAsk() throws {
        try feed(4...9)
        XCTAssertTrue(hasWeek(on: 9))
        XCTAssertFalse(hasWeek(on: 30))
    }

    func testTheExplanationSaysWhatComesAndThatIOSAsksNext() {
        for reason in [NotificationAsk.Reason.partner, .digest] {
            XCTAssertTrue(reason.message.hasSuffix("You'll be asked to allow notifications next."))
        }
        XCTAssertNotEqual(NotificationAsk.Reason.partner.title, NotificationAsk.Reason.digest.title)
    }
}
