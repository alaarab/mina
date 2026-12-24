import CoreData
import XCTest
@testable import Mina

/// "Dad logged temperature · 38.6 °C", with a newborn and a toddler at home.
final class PartnerAlertChildTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var newborn: Baby!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        newborn = try logbook.createBaby(name: "Olivia", birthDate: now.addingTimeInterval(-4 * 86_400), in: context)
    }
    override func tearDown() { (newborn, logbook) = (nil, nil) }

    private func alert(_ kind: EntryKind, _ configure: (inout EntryDraft) -> Void = { _ in }) throws -> PartnerAlerts.Message {
        var draft = EntryDraft(kind: kind, startedAt: now)
        configure(&draft)
        let entry = try logbook.add(draft, to: newborn, in: context)
        entry.loggedBy = "Dad"
        return PartnerAlerts.message(for: entry, unit: .milliliters, now: now)
    }

    func testEveryAlertSaysWhichChild() throws {
        _ = try logbook.createBaby(name: "Zayn", birthDate: now.addingTimeInterval(-790 * 86_400), in: context)
        for kind in EntryKind.allCases {
            let message = try alert(kind) { $0.note = "Slept badly" }
            XCTAssertTrue(message.title.contains("Olivia"), "\(kind): \(message.title)")
        }
        XCTAssertEqual(try alert(.temperature) { $0.temperatureC = 38.6 }.title, "Dad logged temperature for Olivia")
        XCTAssertEqual(try alert(.note) { $0.note = "Slept badly" }.title, "Dad added a note for Olivia")
    }

    func testWithOneChildTheWordsStay() throws {
        XCTAssertEqual(try alert(.temperature) { $0.temperatureC = 38.6 }.title, "Dad logged temperature")
        XCTAssertEqual(try alert(.note) { $0.note = "Slept badly" }.title, "Dad added a note")
    }
}
