import CoreData
import XCTest
@testable import Mina

/// "I'm joining my partner" turns the first screen into a list of steps, across
/// launches, until the log is here.
final class WaitingForTheInviteTests: XCTestCase {
    private let key = "onboarding.waitingForInvite"
    private var logbook: Logbook!

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        Prefs.defaults.set(true, forKey: key)
    }
    override func tearDown() {
        Prefs.defaults.removeObject(forKey: key)
        logbook = nil
    }

    /// He joined in her first week. When sharing stopped months later, the first
    /// screen still said "Waiting for the shared log. It appears here by itself."
    func testTheWaitIsOverOnceALogIsHere() throws {
        Invite.arrived([], isShared: { _ in true })
        XCTAssertTrue(Prefs.defaults.bool(forKey: key), "nothing has come yet")
        let mina = try logbook.createBaby(name: "Mina", birthDate: .now, in: logbook.persistence.container.viewContext)
        Invite.arrived([mina], isShared: { _ in true })
        Invite.arrived([], isShared: { _ in true })
        XCTAssertFalse(Prefs.defaults.bool(forKey: key), "the log came and has gone")
    }
}
