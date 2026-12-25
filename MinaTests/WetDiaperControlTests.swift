import CoreData
import XCTest
@testable import Mina

/// A wet diaper was the one thing of an ordinary night that no button logged on
/// a locked phone.
final class WetDiaperControlTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }
    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (baby, logbook) = (nil, nil)
    }

    func testTheWetDiaperControlSaysWhenItWasLogged() throws {
        func control(_ now: Date) -> String { ControlState.load(logbook: logbook, context: context, now: now).wetValue }
        XCTAssertEqual(control(.now), "Log it now")
        var draft = EntryDraft(kind: .diaper, startedAt: .now.addingTimeInterval(-7200))
        draft.diaper = .wet
        try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(control(.now), "Last \(Format.time(draft.startedAt))")
        draft.startedAt = .now.addingTimeInterval(-3600)
        draft.diaper = .dirty
        try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(control(.now), "Last \(Format.time(.now.addingTimeInterval(-7200)))", "that one wasn't wet")
        draft.startedAt = .now
        draft.diaper = .wet
        logFromWidget(draft, logbook: logbook)
        XCTAssertEqual(control(.now), "Last \(Format.time(draft.startedAt))")
        XCTAssertEqual(control(.now.addingTimeInterval(90_000)), "Log it now")
    }
}
