import CoreData
import XCTest
@testable import Mina

/// The night of 23 hours and the one of 25, where the clocks change at 2 AM, at 1 AM, at 3 AM
/// and at midnight. What is measured is hours that went by, and what is agreed is a clock.
final class NightTheClocksChangeTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, WhileOff.key, Quiet.untilKey, Quiet.morningAfterKey, Quiet.pausedAtKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey, Quiet.hoursSkippedUntilKey]
    private let zone = NSTimeZone.default

    override func setUpWithError() throws {
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_760_000_000), in: context)
        baby.shiftsJSON = String(decoding: try JSONEncoder().encode([
            ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 2 * 60, endMinute: 7 * 60),
        ]), as: UTF8.self)
    }

    override func tearDown() {
        NSTimeZone.default = zone
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        (baby, logbook) = (nil, nil)
    }

    /// A night, by the date of its evening, and how many hours more it has than others.
    private struct Night {
        let calendar: Calendar, evening: DateComponents, more: Double
        init(_ zone: String, _ month: Int, _ day: Int, _ more: Double) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            (self.calendar, evening, self.more) = (calendar, DateComponents(year: 2026, month: month, day: day), more)
        }
        var name: String { "\(calendar.timeZone.identifier), \(more > 0 ? "autumn" : "spring")" }
        /// 24 and more is the morning after.
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            var parts = evening
            (parts.day, parts.hour, parts.minute) = (evening.day! + hour / 24, hour % 24, minute)
            return calendar.date(from: parts)!
        }
        func ago(_ hours: Double) -> String { Format.ago(from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: hours * 3600)) }
    }
    private let nights = [Night("America/New_York", 3, 7, -1), Night("America/New_York", 10, 31, 1), Night("Europe/London", 3, 28, -1), Night("Europe/London", 10, 24, 1),
                          Night("Europe/Berlin", 3, 28, -1), Night("Europe/Berlin", 10, 24, 1), Night("America/Santiago", 9, 5, -1), Night("America/Santiago", 4, 4, 1)]

    // MARK: Hours that went by

    /// Asleep from 8 PM to 6 AM is nine hours or eleven, once, on both of its days.
    func testASleepAcrossIt() throws {
        for night in nights {
            var draft = EntryDraft(kind: .sleep, startedAt: night.at(20))
            draft.endedAt = night.at(30)
            let sleep = try logbook.add(draft, to: baby, in: context), hours = 10 + night.more
            XCTAssertEqual(try XCTUnwrap(sleep.duration()) / 3600, hours, night.name)
            let days = [night.at(12), night.at(36)].map { DaySummary(entries: [sleep], day: $0, now: night.at(40), calendar: night.calendar) }
            XCTAssertEqual(days.map(\.sleepSeconds).reduce(0, +) / 3600, hours, night.name)
            let stats = TrendMath.stats(entries: [sleep], days: 3, now: night.at(40), calendar: night.calendar)
            XCTAssertEqual(stats.map(\.longestSleep).max()! / 3600, hours, night.name)
            context.delete(sleep)
        }
    }

    func testANewerSessionAfterAShortDayClosesTheLeftoverNursingTimer() throws {
        let night = Night("America/New_York", 3, 7, -1)
        let start = night.at(23, 50), now = night.at(48, 10)
        let open = looseEntry(.nursing, at: start) { $0.label = "left:\(start.timeIntervalSince1970)" }
        let ended = looseEntry(.nursing, at: night.at(48, 5)) { $0.endedAt = now }
        let entries = [open, ended]
        let day = DaySummary(entries: entries, day: start, now: now, calendar: night.calendar)
        let trends = TrendMath.stats(entries: entries, days: 3, now: now, calendar: night.calendar)
        XCTAssertEqual(day.nursingSeconds, 0)
        XCTAssertEqual(try XCTUnwrap(trends.first).summary.nursingSeconds, day.nursingSeconds)
    }

    func testTheFirstHourOfALongDayCountsForTheNextDaysAverage() throws {
        let night = Night("America/New_York", 11, 1, 1)
        let first = looseEntry(.bottle, at: night.at(0, 30)) { $0.amountML = 90 }
        let next = looseEntry(.bottle, at: night.at(37)) { $0.amountML = 120 }
        let days = TrendMath.stats(entries: [first, next], days: 3, now: night.at(60), calendar: night.calendar)
        XCTAssertTrue(try XCTUnwrap(days.first { $0.day == night.at(24) }).isFull)
        XCTAssertEqual(DayAverages(days).days, 1)
        XCTAssertEqual(DayAverages(days).bottleML, 120)
    }

    /// Eight hours between two doses are eight hours: at 6 AM after one at 10 PM it can be seven.
    func testTheTimeSinceADose() throws {
        for night in nights {
            NSTimeZone.default = night.calendar.timeZone
            var draft = EntryDraft(kind: .medicine, startedAt: night.at(22))
            draft.label = "Tylenol · 2.5 ml"
            let dose = try logbook.add(draft, to: baby, in: context), hours = 8 + night.more
            let notice = try XCTUnwrap(MedicineName.notice("Tylenol", at: night.at(30), for: baby, in: context, now: night.at(30)))
            XCTAssertTrue(notice.text.hasPrefix("Last logged \(Int(hours)) hours ago: Tylenol"), "\(notice.text), \(night.name)")
            XCTAssertEqual(MedicineName.Given(id: "", name: "", at: night.at(22)).ago(now: night.at(30), calendar: night.calendar), night.ago(hours), night.name)
            context.delete(dose)
        }
    }

    func testTheAlarmIsThreeHoursAfterTheFeed() throws {
        FeedAlarm.gapMinutes = 180
        defer { Prefs.defaults.removeObject(forKey: FeedAlarm.gapKey) }
        for night in nights {
            for hour in 21...30 {
                let fed = night.at(hour, 30)
                XCTAssertEqual(FeedAlarm.fireDate(lastFeed: fed, prediction: nil), fed.addingTimeInterval(3 * 3600))
            }
        }
    }

    /// On the day after, eight a day is on track at any hour: no hour of it counts twice, or not at all.
    func testTheGoalsOfThatDay() {
        for night in nights {
            let midnight = night.calendar.startOfDay(for: night.at(36))
            for quarter in 0..<84 {
                let now = midnight.addingTimeInterval(Double(quarter) * 900)
                guard night.calendar.component(.hour, from: now) < 21 else { continue }
                var summary = DaySummary()
                summary.feeds = Int(now.timeIntervalSince(midnight) / (3 * 3600))
                let feeds = Goals.evaluate(summary: summary, lastFeed: nil, stage: Guidance.stage(forAgeDays: 100), ageDays: 100, custom: [.feeds: 8], now: now, calendar: night.calendar).first { $0.kind == .feeds }
                XCTAssertEqual(feeds?.status, .onTrack, "\(night.name), \(quarter)")
            }
        }
    }

    // MARK: A clock that was agreed

    /// At every minute one of them is on, and it changes once: at 2 AM, or 3 AM where there is no 2 AM.
    func testTheHandoverAtTwo() throws {
        for night in nights {
            var changes: [Date] = []
            var was = true
            for minute in 0..<Int((9 + night.more) * 60) {
                let now = night.at(22).addingTimeInterval(Double(minute) * 60), isOn = Shifts.thisPhoneIsOn(for: baby, at: now, calendar: night.calendar)
                XCTAssertNotNil(Shifts.scheduled(for: baby, at: now, calendar: night.calendar))
                if isOn != was { changes.append(now) }
                was = isOn
            }
            XCTAssertEqual(changes, [night.at(26)], night.name)
            // "Until 2 AM", and when the next one starts, are that moment too.
            // Not 1:45 AM: in London there is none that night in spring.
            let before = night.at(26).addingTimeInterval(-900)
            XCTAssertEqual(Shifts.nextStart(for: baby, after: before, calendar: night.calendar), night.at(26), night.name)
            var noted = WhileOff()
            noted.look(at: baby, now: night.at(20), calendar: night.calendar)
            noted.look(at: baby, now: night.at(32), calendar: night.calendar)
            XCTAssertEqual(noted.notes[baby.id!.uuidString]?.last, WhileOff.Stretch(from: night.at(26), to: night.at(31)), night.name)
        }
    }

    /// Quiet until 1:30 AM, in the night with two of them. In the hour that came again it
    /// was quiet "until 1:30" of the next day, and alerts turned back on then stayed on that night too.
    func testQuietUntilHalfPastOne() throws {
        let night = nights[1]
        (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = (true, 20 * 60, 90)
        let first = night.at(25, 30), again = first.addingTimeInterval(3600)
        XCTAssertEqual(Quiet.end(now: night.at(24, 50), calendar: night.calendar), first)
        XCTAssertEqual(Quiet.end(now: again.addingTimeInterval(-600), calendar: night.calendar), again)
        Quiet.resume(now: again.addingTimeInterval(-600), calendar: night.calendar)
        XCTAssertEqual(Quiet.hoursSkippedUntil, again)
        XCTAssertFalse(Quiet.isQuiet(at: again.addingTimeInterval(-300), calendar: night.calendar))
        XCTAssertTrue(Quiet.isQuiet(at: night.at(44, 30), calendar: night.calendar), "the next evening")
    }

    func testUntilSevenInTheMorning() {
        for night in nights {
            NSTimeZone.default = night.calendar.timeZone
            Quiet.pause(.morning, now: night.at(22))
            XCTAssertEqual(Quiet.end(now: night.at(23), calendar: night.calendar), night.at(31), night.name)
            XCTAssertEqual(night.at(31).timeIntervalSince(night.at(22)) / 3600, 9 + night.more, night.name)
        }
    }
}
