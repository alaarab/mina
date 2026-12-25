import CoreData
import XCTest
@testable import Mina

/// Twins, Ada's log shared by the other parent and Bea's on this phone. Ada is
/// the one picked, and her log's file didn't open, so only Bea can be shown.
final class OneLogClosedTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var ada: Baby!, bea: Baby!
    private let keys = [Prefs.selectedBabyKey, Prefs.shownBabyKey, "merge.into"]

    override func setUpWithError() throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: .now, in: context)
        bea = try logbook.createBaby(name: "Bea", birthDate: .now, in: context)
    }
    override func tearDown() { clear(); ada = nil; bea = nil; logbook = nil }
    private func clear() { for key in keys { Prefs.defaults.removeObject(forKey: key) } }

    private func shown(_ babies: [Baby]) -> Baby? { PersistenceController.preferred(babies, isShared: { $0 == self.ada }) }

    // MARK: Is it her?

    func testBeaStandsInForThePickedAda() {
        Prefs.selectedBabyID = ada.id
        XCTAssertEqual(shown([bea]), bea)
        XCTAssertTrue(logbook.isStandIn(among: [bea], logOpened: false))
        XCTAssertFalse(logbook.isStandIn(among: [ada], logOpened: false), "Ada's is here, the other one isn't")
        XCTAssertFalse(logbook.isStandIn(among: [bea], logOpened: true), "Ada's log was taken off this phone")
    }

    /// Nobody picks when there was only ever one on screen.
    func testNorWasSheEverPicked() {
        XCTAssertFalse(logbook.isStandIn(among: [bea], logOpened: false), "nothing says it was another")
        logbook.rememberShown(ada, logOpened: true)
        XCTAssertTrue(logbook.isStandIn(among: [bea], logOpened: false))
    }

    /// Ada's parents stopped sharing in May. The file fails in June.
    func testOneThatLeftBeforeIsNotWaitedFor() {
        Prefs.selectedBabyID = ada.id
        logbook.rememberShown(bea, logOpened: true)
        XCTAssertFalse(logbook.isStandIn(among: [bea], logOpened: false))
    }

    func testAMergedLogIsNotMissing() {
        let old = UUID()
        Prefs.selectedBabyID = old
        Prefs.defaults.set([old.uuidString: bea.id!.uuidString], forKey: "merge.into")
        XCTAssertFalse(logbook.isStandIn(among: [bea], logOpened: false))
    }

    // MARK: Widgets, Control Center, the watch

    /// They have no room to say whose log it is. One tap on "Bottle" gave Ada's to Bea.
    func testTheyDoNotGoByTheStandIn() throws {
        Prefs.selectedBabyID = ada.id
        XCTAssertTrue(logbook.knowsWhichBaby(in: context, logOpened: false), "it is the other log that didn't open")
        context.delete(ada)
        try context.save()
        XCTAssertFalse(logbook.knowsWhichBaby(in: context, logOpened: false))
        XCTAssertTrue(logbook.knowsWhichBaby(in: context, logOpened: true))
    }

    /// The same for Siri with nobody picked: "log a bottle" went to Bea.
    func testSiriAsksForNobodyElsesLog() throws {
        let (ada, bea) = (UUID(), UUID())
        XCTAssertThrowsError(try BabyChoice.pick(nil, from: [bea], selected: nil, shown: ada, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        XCTAssertEqual(try BabyChoice.pick(bea, from: [bea], selected: nil, shown: ada, logOpened: false), bea, "Bea was named")
        XCTAssertNil(try BabyChoice.pick(nil, from: [bea], selected: nil, shown: bea, logOpened: false))
        XCTAssertNil(try BabyChoice.pick(nil, from: [bea], selected: nil, shown: ada, logOpened: true))
    }

    // MARK: She comes back

    func testAdaIsShownAgainOnceHerLogOpens() {
        logbook.rememberShown(ada, logOpened: true)
        logbook.rememberShown(bea, logOpened: false)
        XCTAssertEqual(shown([ada, bea]), ada)
        XCTAssertTrue(logbook.isStandIn(among: [bea], logOpened: false), "still so at the next launch")
    }

    /// A log both parents share holds both twins, so neither goes before the other.
    func testAlsoWhenBothAreShared() {
        logbook.rememberShown(bea, logOpened: true)
        logbook.rememberShown(ada, logOpened: false)
        XCTAssertEqual(PersistenceController.preferred([ada, bea], isShared: { _ in true }), bea)
    }

    /// The whole of it with real files, of which the shared one can't be read.
    func testWithTheSharedFileClosed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func close(_ persistence: PersistenceController) throws {
            let coordinator = persistence.container.persistentStoreCoordinator
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }
        func setReadable(_ readable: Bool) throws {
            try FileManager.default.setAttributes([.posixPermissions: readable ? 0o644 : 0], ofItemAtPath: folder.appendingPathComponent("Mina-shared.sqlite").path)
        }

        let before = PersistenceController(cloud: false, folder: folder), writing = before.container.viewContext
        try Logbook(persistence: before).createBaby(name: "Bea", birthDate: .now, in: writing)
        let ada = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: writing) as! Baby
        ada.id = UUID()
        ada.name = "Ada"
        writing.assign(ada, to: try XCTUnwrap(before.sharedStore))
        try writing.save()
        Prefs.selectedBabyID = ada.id
        try close(before)

        try setReadable(false)
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer { try? close(persistence) }
        let logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        XCTAssertNotNil(persistence.loadError)
        let bea = try XCTUnwrap(logbook.currentBaby(in: context))
        XCTAssertEqual(bea.displayName, "Bea")
        XCTAssertFalse(ControlState.load(logbook: logbook, context: context).hasBaby)
        XCTAssertThrowsError(try logbook.babyForTap(on: nil, in: context))
        XCTAssertEqual(try logbook.babyForTap(on: bea.id?.uuidString, in: context), bea, "a button drawn with her name")

        try setReadable(true)
        persistence.openMissingStores()
        XCTAssertNil(persistence.loadError)
        XCTAssertEqual(logbook.currentBaby(in: context)?.displayName, "Ada")
        XCTAssertTrue(ControlState.load(logbook: logbook, context: context).hasBaby)
    }
}
