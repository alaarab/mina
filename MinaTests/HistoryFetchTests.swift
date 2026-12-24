import CoreData
import XCTest
@testable import Mina

/// The search as the store runs it.
final class HistoryFetchTests: XCTestCase {
    func testSearchesFindWhatTheRowsSay() throws {
        let persistence = PersistenceController(inMemory: true)
        let logbook = Logbook(persistence: persistence)
        let context = persistence.container.viewContext
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
        let twin = try logbook.createBaby(name: "Twin", birthDate: start, in: context)
        func log(_ kind: EntryKind, by name: String, to baby: Baby, _ configure: (inout EntryDraft) -> Void = { _ in }) throws {
            var draft = EntryDraft(kind: kind, startedAt: start)
            draft.loggedBy = name
            configure(&draft)
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        try log(.diaper, by: "Mom", to: baby) { $0.diaper = .wet }
        try log(.diaper, by: "Dad", to: baby) { $0.diaper = .dirty }
        try log(.diaper, by: "Mom", to: baby) { $0.diaper = .both }
        try log(.nursing, by: "Mom", to: baby) { $0.side = .left; $0.endedAt = start.addingTimeInterval(600) }
        try log(.bottle, by: "Dad", to: baby) { $0.amountML = 90; $0.note = "Spit up a little" }
        try log(.medicine, by: "Dad", to: baby) { $0.label = "Vitamin D · 400 IU" }
        try log(.diaper, by: "Mom", to: twin) { $0.diaper = .wet }
        try context.save()

        func count(_ query: String, _ filter: HistoryFilter = .all) throws -> Int {
            let request = LogEntry.request()
            request.predicate = HistoryFilter.predicate(baby: baby, filter: filter, query: query)
            return try context.count(for: request)
        }
        XCTAssertEqual(try count(""), 6, "the twin's log stays out")
        XCTAssertEqual(try count("wet"), 2)
        XCTAssertEqual(try count("dirty"), 2)
        XCTAssertEqual(try count("wet & dirty"), 1)
        XCTAssertEqual(try count("Wet diaper"), 2)
        XCTAssertEqual(try count("diapers by mom"), 2)
        XCTAssertEqual(try count("nursed left"), 1)
        XCTAssertEqual(try count("feeds"), 2)
        XCTAssertEqual(try count("vitamin d"), 1)
        XCTAssertEqual(try count("spit up", .feeds), 1)
        XCTAssertEqual(try count("spit up", .diapers), 0)
        XCTAssertEqual(try count("mom bottle"), 0)
    }
}
