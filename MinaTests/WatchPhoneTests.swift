import CoreData
import XCTest
@testable import Mina

/// A new watch app beside the 1.1.1 one on the phone, for as long as the phone
/// takes to update. "Asleep" got "Unknown action" and a buzz as if it was saved,
/// and a tap out of reach was "Saved" and never seen again.
final class WatchPhoneTests: XCTestCase {
    /// What 1.1.1 sends and the taps it knows (4fbace4).
    private let status111: [String: Any] = ["babyID": UUID().uuidString, "babyName": "Mina", "lastFeedTitle": "No feeds yet", "lastBottleML": 90.0, "unit": "ounces"]
    private let actions111: Set = ["bottle", "pee", "poop", "sleep"]
    private let actions = ["bottle", "pee", "poop", "asleep", "awake"]

    func testEveryButtonWorksWith111() {
        let phone = WatchPhone(status: status111)
        XCTAssertEqual(Set(actions.map(phone.action)), actions111)
        XCTAssertFalse(phone.takesQueuedTaps)
    }

    func testThisVersionIsToldWhichWay() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        for status in [logbook.watchStatus(for: baby, in: context), logbook.watchStatus(for: nil, in: context), [:]] {
            let phone = WatchPhone(status: status)
            XCTAssertEqual(actions.map(phone.action), actions)
            XCTAssertTrue(phone.takesQueuedTaps)
        }
    }
}
