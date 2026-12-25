import CoreData
import XCTest
@testable import Mina

/// With one phone and no shifts nothing on Today said that Mina can wake a
/// parent. It is said once, and not on the first evening.
@MainActor
final class FeedAlarmOfferTests: XCTestCase {
    override func setUp() async throws { clear() }
    override func tearDown() async throws { clear() }

    private func clear() {
        for key in [FeedAlarmOffer.readyKey, FeedAlarmOffer.answeredKey, FeedAlarm.gapKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    func testItComesUpInTheVisitAfterTheFirstFeeds() async throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_780_000_000), in: context)
        let visit = TodayVisit()
        func open() {
            visit.ended()
            visit.began(hasFeeds: FeedAlarmOffer.hasFeeds(in: context))
        }
        func log(_ kind: EntryKind, hour: Double) throws {
            try logbook.add(EntryDraft(kind: kind, startedAt: Date(timeIntervalSince1970: 1_780_000_000 + hour * 3600)), to: baby, in: context)
        }
        open()
        XCTAssertFalse(visit.offersAlarm, "the first launch")
        for hour in [0.0, 3] { try log(.bottle, hour: hour) }
        try log(.diaper, hour: 4)
        open()
        open()
        XCTAssertFalse(visit.offersAlarm, "two feeds and a diaper")
        try log(.nursing, hour: 6)
        visit.began(hasFeeds: true)
        XCTAssertFalse(visit.offersAlarm, "still the visit the third was logged in")
        open()
        XCTAssertFalse(visit.offersAlarm, "a phone that got its log back has all her feeds in its first visit")
        open()
        XCTAssertTrue(visit.offersAlarm)
    }

    func testOnlyWhileTheAlarmWasNeverTouched() async throws {
        func isOpen(alarm: Bool? = nil, remindersOn: Bool = false, answered: Bool = false, isSupported: Bool = true) -> Bool {
            FeedAlarmOffer.isOpen(alarm: alarm, remindersOn: remindersOn, answered: answered, isSupported: isSupported)
        }
        XCTAssertTrue(isOpen())
        XCTAssertFalse(isOpen(alarm: true))
        XCTAssertFalse(isOpen(alarm: false), "turned off by hand")
        XCTAssertFalse(isOpen(remindersOn: true), "found in Settings, right next to it")
        XCTAssertFalse(isOpen(answered: true), "Not now is for good")
        XCTAssertFalse(isOpen(isSupported: false), "before iOS 26 there is no alarm")
    }

    func testItSaysWhenItWouldRing() async throws {
        XCTAssertTrue(FeedAlarmOffer.detail.hasPrefix("It rings 3h after the last feed"), FeedAlarmOffer.detail)
    }
}
