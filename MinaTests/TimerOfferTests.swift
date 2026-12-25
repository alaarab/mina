import CoreData
import XCTest
@testable import Mina

/// The buttons on the Lock Screen come with a switch that is off, and nobody
/// looks for them there. Today says so under a running timer, a few times.
final class TimerOfferTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var defaults: UserDefaults!
    private var policy: CareTimerPolicy!
    private let suite = "TimerOfferTests"
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        policy = CareTimerPolicy(defaults: defaults, deviceID: Prefs.deviceID)
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (policy, defaults, baby, logbook) = (nil, nil, nil, nil)
    }

    private func nurse(minutesAgo: Double = 5) throws -> LogEntry {
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-minutesAgo * 60), in: context)
    }

    func testTurnOnPutsUpTheTimerThatIsRunning() throws {
        let timer = try nurse()
        XCTAssertTrue(policy.offers(timer, now: now))
        policy.turnOn(from: timer)
        XCTAssertEqual(policy.running(for: baby, in: context, now: now).map(\.id), [timer.id])
        XCTAssertFalse(policy.offers(timer, now: now))
        policy.setEnabled(false, for: .nursing, now: now)
        XCTAssertFalse(policy.offers(timer, now: now), "off again in Settings")
    }

    func testItIsOfferedInThreeSessionsAndStaysForAllOfEach() throws {
        for _ in 1...3 {
            let timer = try nurse()
            for _ in 1...4 {
                XCTAssertTrue(policy.offers(timer, now: now))
                policy.noteOffer(of: timer)
            }
            try logbook.endNursing(timer, at: now, in: context)
        }
        XCTAssertFalse(policy.offers(try nurse(), now: now))
        let nap = try logbook.add(EntryDraft(kind: .sleep, startedAt: now), to: baby, in: context)
        XCTAssertTrue(policy.offers(nap, now: now), "that one has its own switch")
    }

    func testNotNowIsTheLastOfIt() throws {
        policy.setEnabled(false, for: .nursing, now: now)
        XCTAssertFalse(policy.offers(try nurse(), now: now))
        XCTAssertTrue(policy.running(for: baby, in: context, now: now).isEmpty)
    }

    /// Turning it on would show nothing.
    func testNotUnderATimerTheLockScreenWouldNotShow() throws {
        let timer = try nurse()
        timer.deviceID = "kims-phone"
        XCTAssertFalse(policy.offers(timer, now: now))
        timer.deviceID = Prefs.deviceID
        XCTAssertFalse(policy.offers(timer, now: now.addingTimeInterval(CareTimerPolicy.maximumAge)))
    }
}

/// One question at a time: the timer's waits while Today offers the alarm.
@MainActor
final class TimerOfferWaitsTests: XCTestCase {
    func testTheAlarmIsOfferedFirst() async {
        let keys = [FeedAlarmOffer.readyKey, FeedAlarmOffer.answeredKey, FeedAlarm.onKey, Reminders.feedKey]
        let before = keys.map { Prefs.defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { Prefs.defaults.set(value, forKey: key) } }
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        Prefs.defaults.set(true, forKey: FeedAlarmOffer.readyKey)
        let visit = TodayVisit()
        visit.began(hasFeeds: true)
        XCTAssertFalse(FeedAlarmOffer.isUp(isForHer: true, visit: visit), "the question about notifications may still come")
        visit.asksNothing()
        XCTAssertEqual(FeedAlarmOffer.isUp(isForHer: true, visit: visit), FeedAlarm.isSupported)
        XCTAssertFalse(FeedAlarmOffer.isUp(isForHer: false, visit: visit))
        Prefs.defaults.set(true, forKey: FeedAlarmOffer.answeredKey)
        XCTAssertFalse(FeedAlarmOffer.isUp(isForHer: true, visit: visit))
    }
}
