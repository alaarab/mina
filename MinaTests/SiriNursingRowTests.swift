import CoreData
import XCTest
@testable import Mina

/// Nursing logged by Siri on 1.1.1 has no end and no side log. A row answers
/// for it without asking the log, and has to say what the totals say.
final class SiriNursingRowTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    func testARowSaysWhatTheWholeLogWouldSay() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        func nursing(_ hours: Double, label: String?) throws -> LogEntry {
            let entry = try logbook.add(EntryDraft(kind: .nursing, startedAt: start.addingTimeInterval(hours * 3600)), to: baby, in: context, save: false)
            (entry.endedAt, entry.label) = (nil, label)
            return entry
        }
        let bySiri = try nursing(0, label: nil)
        let withNote = try nursing(1, label: "left 15m")
        let timer = try nursing(2, label: "left:\(start.timeIntervalSince1970 + 7200)")
        let newestBySiri = try nursing(3, label: nil)
        try context.save()

        let now = start.addingTimeInterval(3.5 * 3600)
        let all = logbook.entries(for: baby, from: .distantPast, in: context)
        for entry in [bySiri, withNote, timer, newestBySiri] {
            let answer = try XCTUnwrap(entry.openTimer(now: now))
            XCTAssertEqual(answer.isRunning, OpenTimers.running(.nursing, in: all) === entry)
            XCTAssertEqual(answer.end, OpenTimers.end(of: entry, in: all, now: now))
        }
        for entry in [bySiri, withNote, newestBySiri] {
            XCTAssertEqual(entry.duration(now: now), 0, "nobody knows how long it took")
            XCTAssertEqual(entry.title(unit: .ounces, now: now), "Nursed")
        }
        XCTAssertEqual(timer.duration(now: now), 3600, "a real timer still ends at the next feed")
    }
}
