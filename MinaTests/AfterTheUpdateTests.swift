import CoreData
import XCTest
@testable import Mina

/// The first days on a new version. A phone that updated itself overnight is
/// opened to log a feed, and Mina had up to four things to say first.
@MainActor
final class AfterTheUpdateTests: XCTestCase {
    private var settings: UserDefaults!
    private var calendar = Calendar(identifier: .gregorian)

    override func setUp() async throws {
        settings = UserDefaults(suiteName: "after-the-update")
        settings.removePersistentDomain(forName: "after-the-update")
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
    }

    override func tearDown() async throws { settings.removePersistentDomain(forName: "after-the-update") }

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: hour, minute: minute))!
    }

    private func isCalm(at hour: Int, version: String = "1.2.0") -> Bool {
        TodayVisit.isCalm(at: time(hour), version: version, in: settings, calendar: calendar)
    }

    /// Opens Mina, with nothing to ask about notifications.
    private func open(_ visit: TodayVisit, calm: Bool = false) {
        visit.ended()
        visit.began(hasFeeds: false, calm: calm)
        visit.asksNothing()
    }

    // MARK: The first visit, and the night

    func testTheFirstVisitAfterAnUpdateAsksNothing() async throws {
        settings.set("1.1.1", forKey: Changelog.seenKey)
        XCTAssertTrue(isCalm(at: 9), "just updated")
        XCTAssertFalse(isCalm(at: 12), "What's new is still unread, but that is no reason")
        XCTAssertTrue(isCalm(at: 12, version: "1.2.1"))
        XCTAssertFalse(isCalm(at: 13, version: "1.2.1"))
    }

    /// Its setup has marked What's new as seen.
    func testANewInstallIsNoUpdate() async throws {
        settings.set("1.2.0", forKey: Changelog.seenKey)
        XCTAssertFalse(isCalm(at: 9), "the phone that joins is asked for a name in its first visit")
    }

    func testAPhoneThatNeverKeptTrackIsAnUpdate() async throws {
        XCTAssertTrue(isCalm(at: 9))
        XCTAssertFalse(isCalm(at: 9))
    }

    func testAtNightEveryVisitIsCalm() async throws {
        _ = isCalm(at: 9)
        for hour in [22, 23, 0, 3, 5] { XCTAssertTrue(isCalm(at: hour), "at \(hour)") }
        for hour in [6, 14, 21] { XCTAssertFalse(isCalm(at: hour), "at \(hour)") }
    }

    /// The first launch at 3 AM is the visit that asks nothing. The one at 7 is another.
    func testAnUpdateOpenedAtNightDoesNotHoldTheMorningBack() async throws {
        settings.set("1.1.1", forKey: Changelog.seenKey)
        XCTAssertTrue(isCalm(at: 3))
        XCTAssertFalse(isCalm(at: 7))
    }

    func testACalmVisitAsksNothing() async throws {
        let visit = TodayVisit(defaults: settings)
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name)
        open(visit, calm: true)
        XCTAssertNil(visit.question(among: [.name, .lockScreenTimer(.nursing)]), "the card of the evening is gone at 3 AM")
        XCTAssertFalse(visit.asksToMerge())
        visit.asksNothing()
        XCTAssertFalse(visit.hasRoom, "Mina is active again, in the same visit")
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name, "back in the morning")
    }

    /// A reminder that can't come up would let them sleep through the feed.
    func testInACalmVisitOnlyAReminderAsksForNotifications() async throws {
        let keys = [Reminders.feedKey, CareSchedule.remindersKey, Prefs.partnerAlertsKey, WeeklyDigest.onKey]
        let before = keys.map { Prefs.defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { Prefs.defaults.set(value, forKey: key) } }
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        func reason(isCalm: Bool) -> NotificationAsk.Reason? {
            NotificationAsk.reason(hasPartner: true, hasWeek: true, isCalm: isCalm, now: time(12), calendar: calendar)
        }
        XCTAssertEqual(reason(isCalm: false), .partner)
        XCTAssertNil(reason(isCalm: true))
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        XCTAssertEqual(reason(isCalm: true), .reminder)
    }

    func testTheIdeaOfTheDayIsForTheDay() async throws {
        for hour in [22, 3, 5] { XCTAssertFalse(DailyIdea.isDay(time(hour), calendar: calendar), "at \(hour)") }
        for hour in [6, 12, 21] { XCTAssertTrue(DailyIdea.isDay(time(hour), calendar: calendar), "at \(hour)") }
    }

    // MARK: Asked before

    /// Under the names 1.1.1 wrote: "Keep both", a Lock Screen timer turned off
    /// again, and the feed alarm turned off again.
    func testWhatWasAnsweredOn111IsNotAskedAgain() async throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let own = try logbook.createBaby(name: "Ada", birthDate: time(0).addingTimeInterval(-95 * 86_400), in: context)
        let shared = try logbook.createBaby(name: "Ada", birthDate: own.birthDate!, in: context)
        let offer = try XCTUnwrap(MergeOffer.find(in: [own, shared], isShared: { $0 == shared }, skipping: { _ in false }))
        XCTAssertTrue(offer.stands)
        let declined = "merge.declined.\(own.id!.uuidString)"
        Prefs.defaults.set(true, forKey: declined)
        defer { Prefs.defaults.removeObject(forKey: declined) }
        XCTAssertFalse(offer.stands)

        let timer = try logbook.startNursing(side: .left, for: own, in: context)
        let policy = CareTimerPolicy(defaults: settings, deviceID: Prefs.deviceID)
        XCTAssertTrue(policy.offers(timer))
        settings.set(false, forKey: "liveActivity.nursing.enabled")
        XCTAssertFalse(policy.offers(timer))

        XCTAssertEqual(FeedAlarm.onKey, "feedAlarmOn")
        XCTAssertTrue(FeedAlarmOffer.isOpen(alarm: nil, remindersOn: false, answered: false, isSupported: true))
        XCTAssertFalse(FeedAlarmOffer.isOpen(alarm: false, remindersOn: false, answered: false, isSupported: true))
    }

    // MARK: One question a visit

    /// After the name was given, or waved away, the Lock Screen timer came up in its place.
    func testAnAnswerDoesNotBringTheNextQuestion() async throws {
        let visit = TodayVisit(defaults: settings)
        open(visit)
        XCTAssertEqual(visit.question(among: [.name, .lockScreenTimer(.nursing)]), .name)
        XCTAssertNil(visit.question(among: [.lockScreenTimer(.nursing)]), "answered")
        XCTAssertNil(visit.question(among: [.alarm, .lockScreenTimer(.nursing)]))
        open(visit)
        XCTAssertEqual(visit.question(among: [.lockScreenTimer(.nursing)]), .lockScreenTimer(.nursing))
        XCTAssertNil(visit.question(among: [.lockScreenTimer(.sleep)]), "she fell asleep after it")
    }

    /// A name can be half typed when her partner's log brings a sleep of 15 hours.
    func testWhatIsBeingAnsweredIsNotTakenAway() async throws {
        let visit = TodayVisit(defaults: settings)
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name)
        XCTAssertEqual(visit.question(among: [.longSleep("15 hours"), .name]), .name)
        XCTAssertFalse(visit.asksToMerge())
        visit.ended()
        XCTAssertEqual(visit.question(among: [.longSleep("15 hours"), .name]), .name, "a look at a message in between")
        open(visit)
        XCTAssertEqual(visit.question(among: [.longSleep("15 hours"), .name]), .longSleep("15 hours"))
    }

    /// "Ki", then a look at a message, and back: her partner has logged a sleep of 15
    /// hours meanwhile. The card went for that, and the letters with it.
    func testANameHalfTypedComesFirstInTheNextVisitToo() async throws {
        let visit = TodayVisit(defaults: settings), sleep = TodayVisit.Question.longSleep("15 hours")
        open(visit)
        XCTAssertEqual(visit.question(among: [.name], begun: .name), .name)
        open(visit)
        XCTAssertEqual(visit.question(among: [sleep, .name], begun: .name), .name)
        XCTAssertEqual(visit.question(among: [sleep, .name], begun: nil), .name, "all deleted again, in the same visit")
        XCTAssertNil(visit.question(among: [sleep], begun: nil), "saved")
        open(visit)
        XCTAssertEqual(visit.question(among: [sleep], begun: .name), sleep, "a name given in Settings is no question any more")
        open(visit, calm: true)
        XCTAssertNil(visit.question(among: [.name], begun: .name), "at night it waits, with what was typed")
        open(visit)
        XCTAssertEqual(visit.question(among: [sleep, .name], begun: .name), .name)
    }

    /// It stands below the log buttons, and unseen there it took every visit's question.
    func testAfterThreeVisitsWithTheNameTheOthersGoFirst() async throws {
        let visit = TodayVisit(defaults: settings), timer = TodayVisit.Question.lockScreenTimer(.nursing)
        for number in 1...3 {
            open(visit)
            XCTAssertEqual(visit.question(among: [.name, timer]), .name, "visit \(number)")
            XCTAssertEqual(visit.question(among: [.name, timer]), .name, "drawn again, which is no visit")
        }
        open(visit)
        XCTAssertEqual(visit.question(among: [.name, timer]), timer)
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name, "nothing else to ask")
        open(visit)
        XCTAssertEqual(visit.question(among: [timer, .name], begun: .name), .name, "half typed it is not unseen")
        XCTAssertEqual(TodayVisit(defaults: settings).question(among: [.name]), nil, "no visit yet")
        let next = TodayVisit(defaults: settings)
        open(next)
        XCTAssertEqual(next.question(among: [.name, timer]), timer, "Mina was closed in between")
    }

    func testAQuestionThatComesDueLaterInTheVisitMayStillBeItsOne() async throws {
        let visit = TodayVisit(defaults: settings)
        open(visit)
        XCTAssertNil(visit.question(among: []))
        XCTAssertEqual(visit.question(among: [.lockScreenTimer(.nursing)]), .lockScreenTimer(.nursing), "she started to nurse")
    }

    // MARK: Two logs

    /// It comes as an alert, over the card.
    func testTodayWaitsForTheQuestionAboutTwoLogs() async throws {
        let visit = TodayVisit(defaults: settings)
        visit.hasLogsToMerge = true
        XCTAssertFalse(visit.asksToMerge(), "not before Mina is open")
        open(visit)
        XCTAssertNil(visit.question(among: [.name]))
        XCTAssertTrue(visit.asksToMerge())
        visit.hasLogsToMerge = false
        XCTAssertNil(visit.question(among: [.name]), "that was this visit's")
        XCTAssertTrue(visit.asksToMerge(), "the other twin's log belongs to it")
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name)
    }

    func testTheQuestionAboutTwoLogsWaitsForTheNextVisitOnceTodayHasAsked() async throws {
        let visit = TodayVisit(defaults: settings)
        open(visit)
        XCTAssertEqual(visit.question(among: [.name]), .name)
        visit.hasLogsToMerge = true
        XCTAssertFalse(visit.asksToMerge())
        XCTAssertEqual(visit.question(among: [.name]), .name, "iCloud found the other log while the name was typed")
        open(visit)
        XCTAssertNil(visit.question(among: [.name]), "the card made way")
        XCTAssertTrue(visit.asksToMerge())
    }

    func testTheQuestionAboutNotificationsIsTheOnlyOne() async throws {
        let visit = TodayVisit(defaults: settings)
        visit.began(hasFeeds: false)
        visit.asksAboutNotifications()
        visit.asksNothing()
        XCTAssertNil(visit.question(among: [.name]))
        XCTAssertFalse(visit.asksToMerge())
    }
}
