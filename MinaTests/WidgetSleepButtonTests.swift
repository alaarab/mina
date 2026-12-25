import CoreData
import XCTest
@testable import Mina

final class WidgetSleepButtonTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Test", birthDate: .now, in: context)
    }
    override func tearDown() { baby = nil; logbook = nil }

    private var sleeps: [LogEntry] {
        logbook.entries(for: baby, from: .distantPast, in: context).filter { $0.kind == .sleep }
    }

    func testAWidgetStillSayingAwakeDoesNotStartASecondNap() throws {
        setSleepFromWidget(true, logbook: logbook)
        XCTAssertEqual(sleeps.count, 1)
        try logbook.endSleep(for: baby, in: context)   // the partner, before the widget redraws
        setSleepFromWidget(false, logbook: logbook)
        XCTAssertEqual(sleeps.count, 1)
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
    }

    func testAWidgetStillSayingSleepDoesNotEndTheNap() {
        setSleepFromWidget(true, logbook: logbook)
        setSleepFromWidget(true, logbook: logbook)
        XCTAssertNotNil(logbook.ongoingSleep(for: baby, in: context))
        XCTAssertEqual(sleeps.count, 1)
    }

    func testAButtonDrawnByAnOlderBuildStillToggles() {
        setSleepFromWidget(nil, logbook: logbook)
        XCTAssertNotNil(logbook.ongoingSleep(for: baby, in: context))
        setSleepFromWidget(nil, logbook: logbook)
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
        XCTAssertEqual(sleeps.count, 1)
    }
}
