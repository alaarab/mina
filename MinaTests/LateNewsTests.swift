import CoreData
import XCTest
@testable import Mina

/// Kim gives Tylenol at 1 PM and logs it at 3, or logs it at once and iCloud takes
/// two hours. Whenever Sam's phone hears of it, Sam may be about to give the next.
final class LateNewsTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let threePM = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: threePM.addingTimeInterval(-90 * 86_400), in: context)
    }
    override func tearDown() { (baby, logbook) = (nil, nil) }

    private func entry(_ kind: EntryKind, hoursAgo: Double, _ change: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: threePM.addingTimeInterval(-hoursAgo * 3600))
        change(&draft)
        let entry = try logbook.add(draft, to: baby, in: context)
        (entry.deviceID, entry.loggedBy) = ("kims-phone", "Kim")
        return entry
    }

    private func news(_ entries: [LogEntry]) -> [LogEntry] { PartnerAlerts.news(in: entries, shown: baby, now: threePM) }

    func testADoseIsNewsHoursLater() throws {
        let dose = try entry(.medicine, hoursAgo: 2) { $0.label = "Tylenol · 2.5 ml" }
        let fever = try entry(.temperature, hoursAgo: 5) { $0.temperatureC = 39.1 }
        XCTAssertEqual(news([dose, fever]), [dose, fever])
        XCTAssertTrue(PartnerAlerts.message(for: dose, unit: .ounces, now: threePM).body.hasSuffix("at \(Format.time(threePM.addingTimeInterval(-2 * 3600)))"))
    }

    func testNothingElseIs() throws {
        let entries = [
            try entry(.medicine, hoursAgo: 2) { $0.label = "Vitamin D · 400 IU" },
            try entry(.temperature, hoursAgo: 2) { $0.temperatureC = 36.8 },
            try entry(.bottle, hoursAgo: 2),
            try entry(.medicine, hoursAgo: 25) { $0.label = "Tylenol · 2.5 ml" },
        ]
        XCTAssertEqual(news(entries), [], "and an iCloud catch-up doesn't tell of last week's doses")
    }

    /// "Tylenol at 8 PM", at 3 PM.
    func testYesterdaysDoseSaysSo() throws {
        let dose = try entry(.medicine, hoursAgo: 19) { $0.label = "Tylenol · 2.5 ml" }
        XCTAssertTrue(PartnerAlerts.message(for: dose, unit: .ounces, now: threePM).body.hasSuffix("at \(Format.time(threePM.addingTimeInterval(-19 * 3600))) yesterday"))
        let midnight = Calendar.current.startOfDay(for: threePM), bottle = try entry(.bottle, hoursAgo: 0)
        bottle.startedAt = midnight.addingTimeInterval(-300)
        XCTAssertTrue(PartnerAlerts.message(for: bottle, unit: .ounces, now: midnight.addingTimeInterval(300)).body.hasSuffix("at \(Format.time(midnight.addingTimeInterval(-300)))"), "ten minutes ago")
    }

    /// Among other things it would read as if it had been given just now.
    func testASummarySaysWhenAnOlderDoseWas() throws {
        let dose = try entry(.medicine, hoursAgo: 2) { $0.label = "Tylenol · 2.5 ml" }, wet = try entry(.diaper, hoursAgo: 0.1) { $0.diaper = .wet }
        let body = PartnerAlerts.summary(for: [dose, wet], unit: .ounces, now: threePM).body
        XCTAssertTrue(body.contains("at \(Format.time(threePM.addingTimeInterval(-2 * 3600))), "), body)
    }

    /// A share joined again, or a log merged into this one, brings what this phone has long
    /// been told of. "Tylenol" would be a second dose, "Tylenol at 2:20 PM" is the one from before.
    func testASummarySaysWhenAnyDoseWas() throws {
        let dose = try entry(.medicine, hoursAgo: 0.7) { $0.label = "Tylenol · 2.5 ml" }, wet = try entry(.diaper, hoursAgo: 0.1) { $0.diaper = .wet }
        let vitamin = try entry(.medicine, hoursAgo: 0.6) { $0.label = "Vitamin D" }
        XCTAssertEqual(PartnerAlerts.summary(for: [dose, wet, vitamin], unit: .milliliters, now: threePM).body,
                       "tylenol · 2.5 ml at \(Format.time(threePM.addingTimeInterval(-0.7 * 3600))), wet diaper, vitamin d")
    }

    /// The pickers end at now, so only a clock that is wrong writes it. The dose is no less real.
    func testADoseFromAPhoneWhoseClockIsAhead() throws {
        let dose = try entry(.medicine, hoursAgo: -0.5) { $0.label = "Tylenol · 2.5 ml" }
        let fever = try entry(.temperature, hoursAgo: -3) { $0.temperatureC = 39.1 }
        let bottle = try entry(.bottle, hoursAgo: -0.5), nextWeek = try entry(.medicine, hoursAgo: -30) { $0.label = "Tylenol" }
        XCTAssertEqual(news([dose, fever, bottle, nextWeek]), [dose, fever])
    }
}
