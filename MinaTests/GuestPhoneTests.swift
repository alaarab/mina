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
        for key in [Invite.waitingKey, Invite.openedKey, Invite.sharedBeforeKey, Invite.joinedKey, SharedLogs.key] { Prefs.defaults.removeObject(forKey: key) }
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

    /// With two phones on the log, the other one was always "your partner's". On the sitter's
    /// phone that is her employer.
    func testAGuestIsNotToldOfAPartner() throws {
        XCTAssertEqual(Baby.unnamedOther(isGuest: true, hasManyPhones: false), "someone else")
        XCTAssertEqual(Baby.unnamedOther(isGuest: false, hasManyPhones: false), "your partner", "the phone the log is shared from")
        XCTAssertEqual(Baby.unnamedOther(isGuest: false, hasManyPhones: true), "someone else")
        var troubles = SyncTroubles()
        troubles.failed(SyncTroubles.sharedExport, NSError(domain: "CKErrorDomain", code: SyncTrouble.quotaExceeded))
        let full = try XCTUnwrap(troubles.notSent(inPartnersLog: true)).title
        for words in [NotificationAsk.Reason.partner.title, NotificationAsk.Reason.partner.message, full, ShiftAlarmGap.off.detail, YourName.takenNotice("Sam"), Shifts.standInNotice] {
            XCTAssertNil(words.range(of: "partner", options: .caseInsensitive), words)
        }
    }

    // MARK: The first day

    func testTheDayBeginsWhenTheLogIsHere() throws {
        let mina = try logbook.createBaby(name: "Mina", birthDate: now, in: logbook.persistence.container.viewContext)
        Invite.opened(at: now)
        Invite.arrived([], isShared: { _ in true }, now: now.addingTimeInterval(20))
        XCTAssertEqual(Prefs.defaults.double(forKey: Invite.joinedKey), 0)
        Invite.arrived([mina], isShared: { _ in true }, now: now.addingTimeInterval(60))
        XCTAssertEqual(Prefs.defaults.double(forKey: Invite.joinedKey), now.timeIntervalSince1970 + 60)
        Invite.arrived([mina], isShared: { _ in true }, now: now.addingTimeInterval(9000))
        XCTAssertEqual(Prefs.defaults.double(forKey: Invite.joinedKey), now.timeIntervalSince1970 + 60, "only once")
    }

    func testWhomToCallIsOnTodayThatDayAndForWhoeverOnlyLooks() {
        func isNew(shared: Bool = true, viewOnly: Bool = false, hoursAgo: Double?) -> Bool {
            Invite.isNewHere(isShared: shared, isViewOnly: viewOnly, joinedAt: hoursAgo.map { now.timeIntervalSince1970 - $0 * 3600 } ?? 0, now: now)
        }
        XCTAssertTrue(isNew(hoursAgo: 0))
        XCTAssertTrue(isNew(hoursAgo: 23))
        XCTAssertFalse(isNew(hoursAgo: 25))
        XCTAssertFalse(isNew(hoursAgo: nil), "a parent who joined before this version")
        XCTAssertFalse(isNew(shared: false, hoursAgo: 1), "the sitter's own child")
        XCTAssertTrue(isNew(viewOnly: true, hoursAgo: nil))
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
