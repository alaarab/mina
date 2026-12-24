import CoreData
import XCTest
@testable import Mina

/// Which log a phone shows, and Siri, the widgets and the Watch write to, once
/// a second one arrives from iCloud.
final class AnotherBabyArrivesTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let noon = Date(timeIntervalSince1970: 1_780_000_000)
    private let keys = [Prefs.selectedBabyKey, Prefs.shownBabyKey, Invite.openedKey, Invite.sharedBeforeKey]

    override func setUp() {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }
    override func tearDown() { clear(); logbook = nil }
    private func clear() { for key in keys { Prefs.defaults.removeObject(forKey: key) } }

    private func baby(_ name: String) throws -> Baby { try logbook.createBaby(name: name, birthDate: noon, in: context) }

    /// By name, as every fetch has them.
    private func shown(_ babies: [Baby], shared: [Baby] = []) -> String? {
        PersistenceController.preferred(babies.sorted { $0.displayName < $1.displayName }, isShared: shared.contains)?.displayName
    }

    /// Ada was added on the mother's phone. Her iPad showed Ada from then on,
    /// and a bottle for Mina tapped on its widget went into Ada's log.
    func testAnotherDeviceStaysOnTheBabyItShowed() throws {
        let mina = try baby("Mina")
        XCTAssertEqual(shown([mina]), "Mina")
        Prefs.shownBabyID = mina.id
        let ada = try baby("Ada")
        XCTAssertEqual(shown([mina, ada]), "Mina")
        XCTAssertEqual(shown([mina, ada], shared: [mina, ada]), "Mina", "nor on the partner's iPad")
        Prefs.selectedBabyID = ada.id
        XCTAssertEqual(shown([mina, ada]), "Ada", "picked in Settings")
    }

    func testASharedLogStillGoesBeforeOneOfThisPhones() throws {
        let mine = try baby("Mina"), partners = try baby("Mina")
        Prefs.shownBabyID = mine.id
        XCTAssertEqual(PersistenceController.preferred([mine, partners], isShared: [partners].contains), partners)
        XCTAssertEqual(PersistenceController.preferred([mine], isShared: { _ in false }), mine)
        XCTAssertNil(PersistenceController.preferred([], isShared: { _ in false }))
    }

    /// He had picked his older child's log once. The invite for the new baby
    /// opened, and Mina went on showing the older one as if nothing had come.
    func testAnInviteOpensTheLogItIsForWhateverWasPicked() throws {
        let olivia = try baby("Olivia"), mina = try baby("Mina")
        Prefs.selectedBabyID = olivia.id
        Invite.opened(sharedBefore: [], at: noon)
        Invite.arrived([olivia], isShared: { _ in false }, now: noon.addingTimeInterval(5))
        XCTAssertEqual(shown([olivia]), "Olivia", "not here yet")
        Invite.arrived([olivia, mina], isShared: [mina].contains, now: noon.addingTimeInterval(60))
        XCTAssertEqual(shown([olivia, mina], shared: [mina]), "Mina")

        Prefs.selectedBabyID = olivia.id
        Invite.arrived([olivia, mina], isShared: [mina].contains, now: noon.addingTimeInterval(90))
        XCTAssertEqual(shown([olivia, mina], shared: [mina]), "Olivia", "only once: then it is for the parent to pick")
    }

    func testTheSecondTwinsInviteOpensHerLogWhereverHerNameSorts() throws {
        for name in ["Ada", "Zoe"] {
            clear()
            let mina = try baby("Mina"), twin = try baby(name)
            Prefs.shownBabyID = mina.id
            Invite.opened(sharedBefore: [mina].compactMap(\.id), at: noon)
            Invite.arrived([mina], isShared: { _ in true }, now: noon)
            XCTAssertEqual(shown([mina], shared: [mina]), "Mina")
            Invite.arrived([mina, twin], isShared: { _ in true }, now: noon.addingTimeInterval(60))
            XCTAssertEqual(shown([mina, twin], shared: [mina, twin]), name)
        }
    }

    /// Stopped the same day, the first screen said "Joining your partner's log.
    /// Keep Mina open: the log appears here by itself."
    func testAnInviteWhoseLogCameIsNoLongerOnItsWay() throws {
        let mina = try baby("Mina")
        func isOnItsWay() -> Bool { Invite.isOnItsWay(openedAt: Prefs.defaults.double(forKey: Invite.openedKey), now: noon.addingTimeInterval(3600)) }
        Invite.opened(sharedBefore: [], at: noon)
        Invite.arrived([], isShared: { _ in true }, now: noon)
        XCTAssertTrue(isOnItsWay())
        Invite.arrived([mina], isShared: { _ in true }, now: noon.addingTimeInterval(60))
        XCTAssertFalse(isOnItsWay())
    }

    func testAnOldInviteSwitchesNothing() throws {
        let olivia = try baby("Olivia"), mina = try baby("Mina")
        Prefs.selectedBabyID = olivia.id
        Invite.opened(sharedBefore: [], at: noon)
        Invite.arrived([olivia, mina], isShared: [mina].contains, now: noon.addingTimeInterval(2 * 86_400))
        XCTAssertEqual(shown([olivia, mina], shared: [mina]), "Olivia")
    }
}
