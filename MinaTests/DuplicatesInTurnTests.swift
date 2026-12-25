import CoreData
import XCTest
@testable import Mina

/// On 1.1.1 nothing asked "Did you both log this?", so on the first day after
/// the update every pair since the day before was open at once.
@MainActor
final class DuplicatesInTurnTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)

    override func setUp() async throws { calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York")) }

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: hour, minute: minute))!
    }

    func testOnePairIsAskedAboutAVisitAndDosesAtOnce() async throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: time(12).addingTimeInterval(-90 * 86_400), in: context)
        func log(_ kind: EntryKind, _ at: Date, label: String? = nil, phone: String) throws {
            let entry = try logbook.add(EntryDraft(kind: kind, startedAt: at), to: baby, in: context, save: false)
            (entry.deviceID, entry.createdAt) = (phone, at)
            if let label { entry.label = label }
            if kind == .bottle { entry.amountML = 120 }
        }
        for hour in [1, 7, 11] {
            try log(.bottle, time(hour), phone: "kims-phone")
            try log(.bottle, time(hour, 3), phone: Prefs.deviceID)
        }
        for minute in [0, 20] { try log(.medicine, time(9, minute), label: "Tylenol 2.5 ml", phone: minute == 0 ? "kims-phone" : Prefs.deviceID) }
        try context.save()
        let open = DuplicateQuestion.open(in: logbook.entries(for: baby, from: .distantPast, in: context), answered: "", isViewOnly: false, now: time(13), calendar: calendar)
        XCTAssertEqual(open.count, 4)
        XCTAssertEqual(open.filter(\.isUrgent).map(\.title), ["One dose or two?"], "shown at any hour, beside any other question")

        let due = DuplicateQuestion.due(among: open)
        XCTAssertEqual(due, [11, 7, 1].compactMap { hour in open.first { $0.pair.first.startedAt == time(hour) }.map { .loggedTwice($0.id) } }, "the latest first")
        let visit = TodayVisit()
        visit.began(hasFeeds: false)
        visit.asksNothing()
        XCTAssertEqual(visit.question(among: due), due[0])
        XCTAssertNil(visit.question(among: Array(due.dropFirst())), "answered")
        visit.ended()
        visit.began(hasFeeds: false)
        XCTAssertEqual(visit.question(among: Array(due.dropFirst())), due[1])
        visit.ended()
        visit.began(hasFeeds: false, calm: true)
        XCTAssertNil(visit.question(among: due), "at night the bottles can wait for the morning")
    }
}
