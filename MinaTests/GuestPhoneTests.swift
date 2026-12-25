import CoreData
import XCTest
@testable import Mina

/// The iPhone of a grandparent or a sitter who joins for an evening. Every screen on the
/// way in took them for her other parent.
final class GuestPhoneTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }

    override func tearDown() {
        for key in [Invite.waitingKey, Invite.openedKey, Invite.sharedBeforeKey, SharedLogs.key] { Prefs.defaults.removeObject(forKey: key) }
        Prefs.selectedBabyID = nil
        logbook = nil
    }

    func testNobodyIsCalledAPartnerOnTheWayIn() throws {
        let mina = try logbook.createBaby(name: "Mina", birthDate: now, in: logbook.persistence.container.viewContext)
        XCTAssertNil(SharedLogs.look([mina]) { _ in true })
        let gone = try XCTUnwrap(SharedLogs.look([]) { _ in true })
        for words in [Invite.question, Invite.join, Invite.ownWords, gone, SettingsNotes.quiet] + Invite.steps {
            XCTAssertNil(words.range(of: "partner", options: .caseInsensitive), words)
        }
        XCTAssertTrue(gone.contains("If the parent who shared it stopped that, the log is still on their phone, and a new invite brings it back."), gone)
    }

    /// "Tap “Share with your partner”" was the first step. With somebody on the log already
    /// that button says "Manage sharing".
    func testTheStepsNameNoButtonThatMayNotBeThere() {
        XCTAssertFalse(Invite.steps.joined().contains("“"))
        XCTAssertEqual(Invite.steps.enumerated().map { $1.hasPrefix("\($0 + 1). ") }, [true, true, true])
    }

    // MARK: Settings

    /// "The automatic backups can put it back. They are only on this phone", where there are none.
    func testNoBackupIsPromisedOnAPhoneThatKeepsNone() {
        let guests = SettingsNotes.backups(hasOthers: false, isShared: true)
        XCTAssertTrue(guests.hasPrefix("This log's automatic backups are on the phone of the parent who shared it."), guests)
        XCTAssertFalse(guests.contains("only on this phone"))
        XCTAssertTrue(guests.contains("Importing adds only entries that aren't in the log yet"))
    }
}
