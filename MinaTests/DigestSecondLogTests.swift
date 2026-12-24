import CoreData
import XCTest
@testable import Mina

/// Whoever kept their own log after joining the partner's has her twice. Sunday's
/// numbers came as two babies, both called Mina.
final class DigestSecondLogTests: XCTestCase {
    private let calendar = Calendar.current
    private var fire: Date { WeeklyDigest.nextFireDate(after: Date(timeIntervalSince1970: 1_780_000_000), calendar: calendar) }

    func testOneBabyInTwoLogsIsOneLine() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let shared = try logbook.createBaby(name: "Mina", birthDate: fire.addingTimeInterval(-40 * 86_400), in: context)
        let own = try logbook.createBaby(name: "mina", birthDate: fire.addingTimeInterval(-40 * 86_400), in: context)
        let sister = try logbook.createBaby(name: "Zayn", birthDate: fire.addingTimeInterval(-790 * 86_400), in: context)
        for (baby, feeds) in [(shared, 3), (own, 1), (sister, 2)] {
            for hour in 0..<feeds { try logbook.add(EntryDraft(kind: .bottle, startedAt: fire.addingTimeInterval(-Double(30 + hour) * 3600)), to: baby, in: context, save: false) }
        }
        Prefs.selectedBabyID = shared.id
        defer { Prefs.selectedBabyID = nil }
        let weeks = WeeklyDigest.weeks(until: fire, in: context, logbook: logbook, now: fire, calendar: calendar, isShared: { $0 == shared })
        XCTAssertEqual(weeks.map { "\($0.name) \($0.this.feeds)" }.sorted(), ["Mina 3", "Zayn 2"])
    }
}
