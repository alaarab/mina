import CoreData
import XCTest
@testable import Mina

/// Which twin a button on a widget or in Control Center logs for. It has room
/// for no question, and a bottle in the other one's log looks like hers.
final class WidgetTwinTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var copy: URL!
    private var before: (deviceID: Any?, selected: UUID?, copy: URL?)

    override func setUpWithError() throws {
        before = (Prefs.defaults.object(forKey: Prefs.deviceIDKey), Prefs.selectedBabyID, Prefs.deviceIDCopy)
        copy = FileManager.default.temporaryDirectory.appendingPathComponent("device-id-\(UUID().uuidString)")
        Prefs.deviceIDCopy = copy
        Prefs.selectedBabyID = nil
        Prefs.keepDeviceID(waited: false, copy: copy)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        WidgetTap.save {}
    }

    override func tearDownWithError() throws {
        Prefs.defaults.set(before.deviceID, forKey: Prefs.deviceIDKey)
        Prefs.selectedBabyID = before.selected
        Prefs.deviceIDCopy = before.copy
        try? FileManager.default.removeItem(at: copy)
        WidgetTap.save {}
        logbook = nil
    }

    private func baby(_ name: String) throws -> Baby { try logbook.createBaby(name: name, birthDate: .now, in: context) }
    private func kinds(_ baby: Baby) -> [EntryKind] { logbook.entries(for: baby, from: .distantPast, in: context).map(\.kind) }
    private func state() -> ControlState { ControlState.load(logbook: logbook, context: context) }

    /// What a process finds that first looked before the phone was unlocked.
    private func loseSettings() {
        for key in [Prefs.deviceIDKey, Prefs.selectedBabyKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    func testSavesNothingWhenNobodyCanTellWhichTwin() throws {
        let mina = try baby("Mina"), olivia = try baby("Olivia")
        Prefs.selectedBabyID = olivia.id
        loseSettings()
        XCTAssertEqual(state().bottleValue, "Open Mina", "not the other twin's name, with a button under it")

        logFromWidget(EntryDraft(kind: .bottle), logbook: logbook)
        setSleepFromWidget(true, logbook: logbook)
        XCTAssertEqual(kinds(mina) + kinds(olivia), [])
        XCTAssertEqual(WidgetTap.problem(at: .now)?.text, "Not saved. Open Mina.")
    }

    func testOneBabyNeedsNoSettings() throws {
        let mina = try baby("Mina")
        loseSettings()
        XCTAssertTrue(state().hasBaby)
        logFromWidget(EntryDraft(kind: .bottle), logbook: logbook)
        XCTAssertEqual(kinds(mina), [.bottle])
    }

    /// Most second parents of twins: both came with the invites.
    func testAFamilyThatNeverPickedOneCanStillTap() throws {
        let mina = try baby("Mina"), olivia = try baby("Olivia")
        let state = state()
        logFromWidget(EntryDraft(kind: .bottle), baby: state.tapBaby, logbook: logbook)
        logFromWidget(EntryDraft(kind: .diaper), logbook: logbook)   // a button an earlier version drew
        XCTAssertNil(WidgetTap.problem(at: .now))
        let shown = try XCTUnwrap([mina, olivia].first { $0.displayName == state.name })
        XCTAssertEqual(Set(kinds(shown)), [.bottle, .diaper])
        XCTAssertEqual(kinds(shown == mina ? olivia : mina), [])
    }

    func testAButtonDrawnBeforeTheSecondBabyArrived() throws {
        let mina = try baby("Mina")
        let drawn = state()
        XCTAssertEqual(drawn.tapBaby, mina.id?.uuidString)
        let olivia = try baby("Olivia")
        Prefs.selectedBabyID = olivia.id
        logFromWidget(EntryDraft(kind: .bottle), baby: drawn.tapBaby, logbook: logbook)
        XCTAssertEqual(kinds(mina), [.bottle])
        XCTAssertEqual(kinds(olivia), [])
    }

    func testAButtonLogsForTheBabyItWasDrawnWith() throws {
        let mina = try baby("Mina")
        let olivia = try baby("Olivia")
        Prefs.selectedBabyID = olivia.id
        let drawn = state()
        XCTAssertEqual(drawn.name, "Olivia")
        // Picked in Mina a moment ago; the widget still says Olivia.
        Prefs.selectedBabyID = mina.id
        logFromWidget(EntryDraft(kind: .bottle), baby: drawn.tapBaby, logbook: logbook)
        setSleepFromWidget(true, baby: drawn.tapBaby, logbook: logbook)
        XCTAssertEqual(Set(kinds(olivia)), [.bottle, .sleep])
        XCTAssertEqual(kinds(mina), [])

        // Merged into the partner's log since, then no longer on this phone.
        let shared = try baby("Olivia")
        try logbook.merge(olivia, into: shared, in: context)
        logFromWidget(EntryDraft(kind: .diaper), baby: drawn.tapBaby, logbook: logbook)
        XCTAssertEqual(Set(kinds(shared)), [.bottle, .sleep, .diaper])
        context.delete(shared)
        try context.save()
        logFromWidget(EntryDraft(kind: .diaper), baby: drawn.tapBaby, logbook: logbook)
        XCTAssertEqual(kinds(mina), [])
        XCTAssertEqual(WidgetTap.problem(at: .now)?.text, "Not saved. Open Mina.")
    }
}
