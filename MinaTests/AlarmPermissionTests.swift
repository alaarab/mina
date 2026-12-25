import UserNotifications
import XCTest
@testable import Mina

/// A new phone set up from the old one's backup has the feed alarm on, and iOS
/// has never asked on it whether Mina may ring. The first alarm is wanted when the
/// partner logs a feed, with Mina in the background, where iOS can't ask.
final class AlarmPermissionTests: XCTestCase {
    private func permission(isOn: Bool = true, isOpen: Bool, before: FeedAlarm.Permission, answer: FeedAlarm.Permission = .allowed) async -> (is: FeedAlarm.Permission, asked: Int) {
        var state = before, asked = 0
        let result = await FeedAlarm.permission(isOn: isOn, isOpen: isOpen, state: { state }, ask: {
            asked += 1
            state = answer
        })
        return (result, asked)
    }

    func testNothingIsAskedInTheBackground() async {
        let away = await permission(isOpen: false, before: .notAsked)
        XCTAssertEqual(away.asked, 0, "the answer could take until morning, and everything else waits for it")
        XCTAssertEqual(away.is, .notAsked)
    }

    func testItIsAskedOnceMinaIsOpen() async {
        for answer in [FeedAlarm.Permission.allowed, .denied] {
            let open = await permission(isOpen: true, before: .notAsked, answer: answer)
            XCTAssertEqual(open.asked, 1)
            XCTAssertEqual(open.is, answer)
        }
        for before in [FeedAlarm.Permission.allowed, .denied] {
            let answered = await permission(isOpen: true, before: before)
            XCTAssertEqual(answered.asked, 0)
            XCTAssertEqual(answered.is, before)
        }
        let off = await permission(isOn: false, isOpen: true, before: .notAsked)
        XCTAssertEqual(off.asked, 0, "a parent who doesn't want an alarm")
    }

    /// The reminder leaves feeds in the partner's shift to an alarm that can ring.
    func testTheReminderGoesOnWithoutAnAnswer() {
        XCTAssertTrue(FeedAlarm.canRing(isSupported: true, isOn: true, isBlocked: false, isUnasked: false))
        XCTAssertFalse(FeedAlarm.canRing(isSupported: true, isOn: true, isBlocked: false, isUnasked: true))
        XCTAssertFalse(FeedAlarm.canRing(isSupported: true, isOn: true, isBlocked: true, isUnasked: false))
    }

    func testTheParentIsToldWhatToDo() {
        var baby = FeedAlerts.Outlook()
        (baby.babyID, baby.babyName) = ("mina", "Mina")
        let due = Date(timeIntervalSince1970: 1_780_000_000)
        let content = MissingAlarm.request(for: baby, due: due, now: due.addingTimeInterval(-3600), quietUntil: nil, isUnasked: true).content
        XCTAssertEqual(content.title, "No alarm for Mina's next feed")
        XCTAssertEqual(content.body, "This iPhone hasn't been asked to allow Mina's alarms. Open Mina to allow them, or set an alarm in the Clock app for \(Format.time(due)).")
    }
}
