import CoreData
import XCTest
@testable import Mina

/// The phone of a parent whose partner shared the log, once the log leaves it.
final class LogTakenAwayTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var shared: Set<NSManagedObjectID> = []

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }

    override func tearDown() {
        for key in [Invite.waitingKey, SharedLogs.key] { Prefs.defaults.removeObject(forKey: key) }
        logbook = nil
    }

    private func baby(_ name: String, isShared: Bool = true) throws -> Baby {
        let baby = try logbook.createBaby(name: name, birthDate: .now, in: context)
        if isShared { shared.insert(baby.objectID) }
        return baby
    }

    private func look(_ babies: [Baby]) -> String? { SharedLogs.look(babies) { shared.contains($0.objectID) } }

    /// It was there at bedtime. Then nothing rang, and the first screen was back
    /// as if Mina were new.
    func testItIsSaidOnceThatALogIsGone() throws {
        let mina = try baby("Mina")
        XCTAssertNil(look([mina]))
        XCTAssertEqual(look([])?.hasPrefix("Mina's log isn't on this phone any more"), true)
        XCTAssertNil(look([]))
        XCTAssertNil(look([mina]), "back again")
        XCTAssertNotNil(look([]))
    }

    func testOneTwinOfTwoIsNamed() throws {
        let mina = try baby("Mina"), ada = try baby("Ada")
        XCTAssertNil(look([mina, ada]))
        XCTAssertEqual(look([mina])?.hasPrefix("Ada's log"), true)
    }

    func testNothingIsSaidWhenItWasMergedOrLeftOnPurposeOrWasThisParentsOwn() throws {
        let mina = try baby("Mina"), own = try baby("mina", isShared: false)
        XCTAssertNil(look([mina, own]))
        XCTAssertNil(look([own]), "her log is here")

        XCTAssertNil(look([mina, own]))
        SharedLogs.leave(try XCTUnwrap(mina.id))
        XCTAssertNil(look([]))
    }

    /// "I'm joining my partner" was still remembered months later: the first
    /// screen waited for an invite then, with no way to see a backup.
    func testTheWaitForAnInviteEndsWhenALogIsHere() throws {
        Prefs.defaults.set(true, forKey: Invite.waitingKey)
        Invite.arrived([]) { _ in true }
        XCTAssertTrue(Prefs.defaults.bool(forKey: Invite.waitingKey))
        Invite.arrived([try baby("Mina")]) { _ in true }
        XCTAssertFalse(Prefs.defaults.bool(forKey: Invite.waitingKey))
    }

    func testAnOwnInviteIsNoSharingProblem() {
        XCTAssertEqual(RootAlert.sharing(Invite.ownWords).title(hasLog: true), "This is your own invite")
        XCTAssertEqual(RootAlert.sharing("Offline").title(hasLog: true), "Sharing problem")
    }

    func testItComesBeforeTheOtherQuestions() {
        XCTAssertEqual(RootAlert.next(sharingError: nil, mergeError: nil, mergeResult: "3 entries", offer: nil, gone: "Gone"), .gone("Gone"))
        XCTAssertEqual(RootAlert.next(sharingError: "Offline", mergeError: nil, mergeResult: nil, offer: nil, gone: "Gone"), .sharing("Offline"))
    }
}
