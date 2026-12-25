import CoreData
import XCTest
@testable import Mina

final class TummyTimeIntentTests: XCTestCase {
    private var logbook: Logbook!
    private var mina: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        mina = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-40 * 86_400), in: context)
    }

    override func tearDown() {
        mina = nil
        logbook = nil
    }

    private func say(_ minutes: Int, after later: Double = 0, for baby: Baby? = nil) throws -> String {
        try LogTummyTimeIntent.record(minutes: minutes, for: baby ?? mina, in: context, logbook: logbook, now: now.addingTimeInterval(later * 60))
    }

    private func lengths(_ baby: Baby? = nil) -> [Int] {
        logbook.entries(for: baby ?? mina, from: .distantPast, in: context).filter { $0.kind == .tummyTime }
            .sorted { $0.startedAt! < $1.startedAt! }.map { Int($0.endedAt!.timeIntervalSince($0.startedAt!) / 60) }
    }

    func testItEndsNowAndLastedAsLongAsSaid() throws {
        XCTAssertEqual(try say(10), "Logged 10 minutes of tummy time for Mina.")
        let entry = try XCTUnwrap(logbook.entries(for: mina, from: .distantPast, in: context).first)
        XCTAssertEqual(entry.kind, .tummyTime)
        XCTAssertEqual(entry.startedAt, now.addingTimeInterval(-600))
        XCTAssertEqual(entry.endedAt, now)
        XCTAssertEqual(try say(1, after: 60), "Logged 1 minute of tummy time for Mina.")
    }

    func testToldTwiceItIsOneEntry() throws {
        _ = try say(10)
        XCTAssertEqual(try say(10, after: 1), "Mina's tummy time at \(Format.time(now.addingTimeInterval(-600))) is already logged, 10 minutes.")
        XCTAssertEqual(try say(8, after: 3).contains("already logged"), true)
        XCTAssertEqual(lengths(), [10])
        // "No, fifteen."
        XCTAssertEqual(try say(15, after: 1), "Mina's tummy time was already logged. It's now 15 minutes.")
        XCTAssertEqual(lengths(), [15])
    }

    func testTheNextGoIsItsOwnEntry() throws {
        _ = try say(10)
        _ = try say(5, after: 7)
        XCTAssertEqual(lengths(), [10, 5])
        // Eight minutes really, told as ten.
        _ = try say(10, after: 15)
        XCTAssertEqual(lengths(), [10, 5, 10])
    }

    func testTheTwinHasHerOwn() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
        _ = try say(10)
        XCTAssertEqual(try say(10, after: 1, for: olivia), "Logged 10 minutes of tummy time for Olivia.")
        XCTAssertEqual(lengths(), [10])
        XCTAssertEqual(lengths(olivia), [10])
    }
}
