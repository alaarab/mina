import CoreData
import XCTest
@testable import Mina

/// The phone that joins a partner's log.
final class JoiningTests: XCTestCase {
    private let night = Date(timeIntervalSince1970: 1_780_000_000)

    func testAnOpenedInviteIsWaitedForUntilItFailsOrADayHasGone() throws {
        let suite = "joining.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func onItsWay(after seconds: Double) -> Bool {
            Invite.isOnItsWay(openedAt: defaults.double(forKey: Invite.openedKey), now: night.addingTimeInterval(seconds))
        }
        XCTAssertFalse(onItsWay(after: 0), "no invite was opened")
        Invite.opened(at: night, in: defaults)
        XCTAssertTrue(onItsWay(after: 0))
        XCTAssertTrue(onItsWay(after: 3 * 3600), "offline half the night, and Mina opened again")
        XCTAssertFalse(onItsWay(after: 25 * 3600), "a log that has been left since is not on its way")
        Invite.failed(in: defaults)
        XCTAssertFalse(onItsWay(after: 0), "back to the steps: the invite has to be opened again")
    }

    func testTheMergeQuestionNamesBothWhenTheNamesDiffer() throws {
        let persistence = PersistenceController(inMemory: true)
        let context = persistence.container.viewContext
        func baby(_ name: String) throws -> Baby { try Logbook(persistence: persistence).createBaby(name: name, birthDate: night, in: context) }
        let offer = MergeOffer(local: try baby("Baby"), shared: try baby("Mina"))
        let words = offer.question(entries: 12, partnerIsOnMine: false)
        XCTAssertTrue(words.contains("a log for Baby with 12 entries"), words)
        XCTAssertTrue(words.contains("the log that was shared with you for Mina?"), words)
    }
}
