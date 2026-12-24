import CoreData
import XCTest
@testable import Mina

/// What the watch, the widgets and Control Center say once they are behind the
/// log: a watch a day away from its phone, a widget iOS hasn't redrawn since
/// yesterday, and a parent who may only look.
final class OldNumbersTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// 2:15 in the afternoon, a Wednesday.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 14, minute: 15))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
    }
    override func tearDown() {
        (logbook, baby) = (nil, nil)
    }

    // MARK: Names

    /// One line, cut off at the end, and the end is what a parent looks for.
    func testALongNameLeavesRoomForWhatItIsAbout() {
        XCTAssertEqual(ControlState.named("Asleep since 2:15 PM", "Maximiliana-Theodora Alexandra"), "Maximilian… · Asleep since 2:15 PM")
        XCTAssertEqual(ControlState.named("Awake", "Anne Marie Jo"), "Anne Marie… · Awake", "no space before the dots")
        for name in ["Olivia", "Maximilianus"] { XCTAssertEqual(ControlState.named("Awake", name), "\(name) · Awake") }
        XCTAssertEqual(ControlState.named("Awake", nil), "Awake")
    }
}
