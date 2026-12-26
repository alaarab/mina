import CoreData
import XCTest
@testable import Mina

/// What Ask says about something that isn't in the last two weeks, or that there
/// were more of than it lists. "She never had one" has to be true.
final class AskOlderEntriesTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3, minute: 12))!
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-120 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func log(_ kind: EntryKind, hoursAgo: Double, for child: Baby? = nil, _ configure: (inout EntryDraft) -> Void = { _ in }) throws {
        var draft = EntryDraft(kind: kind, startedAt: now.addingTimeInterval(-hoursAgo * 3600))
        configure(&draft)
        try logbook.add(draft, to: child ?? baby, in: context)
    }

    private func data() throws -> String {
        AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: now), unit: .milliliters, now: now)
    }

    private func line(_ prefix: String, in text: String) -> String? { text.components(separatedBy: "\n").first { $0.hasPrefix(prefix) } }

    /// "When did she last have a fever?", three weeks on. None was in the data, so there had been none.
    func testAFeverThreeWeeksAgoIsStillThere() throws {
        try log(.temperature, hoursAgo: 21 * 24) { $0.temperatureC = 39 }
        for day in 1...13 { try log(.temperature, hoursAgo: Double(day) * 24) { $0.temperatureC = 36.8 } }
        let fever = try XCTUnwrap(line("Last temperature that is a fever", in: data()))
        XCTAssertTrue(fever.contains(Measure.temperature(celsius: 39)) && fever.contains("(21d ago)"), fever)
    }

    /// The readings after it, taken because of it, pushed the fever off the list.
    func testReadingsSinceDontPushTheFeverOut() throws {
        try log(.temperature, hoursAgo: 40) { $0.temperatureC = 38.6 }
        for hour in 1...12 { try log(.temperature, hoursAgo: Double(hour)) { $0.temperatureC = 37 } }
        try log(.checkup, hoursAgo: 100) { $0.label = "4-month checkup" }
        let text = try data()
        XCTAssertTrue(try XCTUnwrap(line("Last temperature that is a fever", in: text)).contains("(1d ago)"), text)
        XCTAssertTrue(text.contains("4-month checkup"), "nor the visit")
    }

    func testNeverLoggedIsSaidOnlyWhenItIsTrue() throws {
        XCTAssertTrue(try data().contains("\nNo temperature is logged.\n") && data().contains("No medicine is logged."))
        try log(.temperature, hoursAgo: 60 * 24) { $0.temperatureC = 37 }
        try log(.medicine, hoursAgo: 60 * 24) { $0.label = "Tylenol · 2.5 mL" }
        let text = try data()
        XCTAssertFalse(text.contains("No temperature is logged.") || text.contains("No medicine is logged."), text)
        XCTAssertTrue(text.contains("No logged temperature is a fever."), text)
        XCTAssertTrue(text.contains("Tylenol · 2.5 mL"), text)
    }

    func testTheLastCheckupAndMilestonesAreThereHoweverOld() throws {
        try log(.checkup, hoursAgo: 60 * 24) { $0.label = "2-month checkup" }
        try log(.milestone, hoursAgo: 50 * 24) { $0.label = "First smile" }
        for hour in 1...6 { try log(.note, hoursAgo: Double(hour)) { $0.note = "Fussy" } }
        let text = try data()
        XCTAssertTrue(text.contains("2-month checkup") && text.contains("★ First smile"), text)
    }

    func testNewerGrowthDoesNotCrowdOutTheDateOfTheLastVisit() throws {
        try log(.checkup, hoursAgo: 60 * 24) { $0.label = "2-month checkup" }
        try log(.vaccine, hoursAgo: 59 * 24) { $0.label = "First shots" }
        for day in 1...6 {
            try log(.growth, hoursAgo: Double(day) * 24) { $0.lengthCM = 60 }
            try log(.note, hoursAgo: Double(day)) { $0.note = "Fussy" }
        }
        let prompt = AskContext.prompt(data: try data(), after: [])
        let visit = now.addingTimeInterval(-60 * 86_400).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        XCTAssertTrue(prompt.contains("\(visit): 2-month checkup"), prompt)
        XCTAssertTrue(prompt.contains("First shots"), prompt)
    }

    /// Two medicines taken in turn and vitamin D are more than the four that fit.
    /// "How many times did she have Tylenol today?" then came out too low.
    func testEveryDoseOfTheLastDayIsListedAndCounted() throws {
        for hour in stride(from: 1.0, to: 24, by: 4) { try log(.medicine, hoursAgo: hour) { $0.label = "Tylenol · 2.5 mL" } }
        try log(.medicine, hoursAgo: 23.5) { $0.label = "Vitamin D · 400 IU" }
        for day in 2...6 { try log(.medicine, hoursAgo: Double(day) * 24) { $0.label = "Vitamin D · 400 IU" } }
        let text = try data(), lines = text.components(separatedBy: "\n")
        let title = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("Medicine, ") })
        XCTAssertEqual(lines[title], "Medicine, 7 entries in the last 24 hours, newest first (more in History):")
        XCTAssertEqual(lines[(title + 1)...].prefix { $0.contains("Tylenol") || $0.contains("Vitamin D") }.count, 7)
    }

    func testAListThatIsCutSaysSo() throws {
        try log(.note, hoursAgo: 30) { $0.note = "Rash" }
        XCTAssertNotNil(line("Notes, newest first:", in: try data()))
        for hour in 1...6 { try log(.note, hoursAgo: Double(hour)) { $0.note = "Fussy" } }
        XCTAssertNotNil(line("Notes, newest first (more in History):", in: try data()))
    }

    func testTheOtherTwinsFeverIsNotHers() throws {
        let twin = try logbook.createBaby(name: "Olivia", birthDate: baby.birthDate!, in: context)
        for hours in [2.0, 720.0] { try log(.temperature, hoursAgo: hours, for: twin) { $0.temperatureC = 39 } }
        XCTAssertTrue(try data().contains("No temperature is logged."))
    }

    // MARK: Just after midnight, and hours later

    /// At ten past midnight "how much did she sleep yesterday?" is about the day
    /// that just ended, and today being empty is no news.
    func testJustAfterMidnightTheDayThatEndedIsYesterday() throws {
        let midnight = Calendar.current.startOfDay(for: now)
        let entries = [looseEntry(.sleep, at: midnight.addingTimeInterval(-5 * 3600), until: midnight.addingTimeInterval(-3600)),
                       looseEntry(.sleep, at: midnight.addingTimeInterval(-30 * 3600), until: midnight.addingTimeInterval(-28 * 3600))]
        let text = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: entries, unit: .ounces, now: midnight.addingTimeInterval(600))
        XCTAssertTrue(try XCTUnwrap(line("Yesterday, ", in: text)).contains("slept 4h"), text)
        XCTAssertEqual(text.components(separatedBy: "\nYesterday, ").count, 2, "one day only")
        let today = try XCTUnwrap(line("Today so far", in: text))
        XCTAssertTrue(today.contains("which began 10m ago") && today.hasSuffix("nothing logged yet"), today)
    }

    /// Ask left open from 1 AM still has "she ate 20 minutes ago" in it at 4.
    func testAnEarlierAnswerIsMarkedAsOld() {
        XCTAssertTrue(AskContext.prompt(data: "", after: [("when did she eat", "20 minutes ago")]).contains("EARLIER IN THIS CHAT (its times and numbers are old, use DATA):\nParent: when did she eat\nYou: 20 minutes ago"))
        XCTAssertFalse(AskContext.prompt(data: "", after: []).contains("EARLIER"))
    }

    // MARK: Room

    /// Everything filled in at once. Past about this size the model refuses to
    /// answer at all, so whatever is added has to come off something else.
    func testAFullLogStillFitsTheModel() {
        // Tylenol and Motrin each take a line of their own.
        checkAFullLogFits(medicines: ["Vitamin D · 400 IU"])
        checkAFullLogFits(medicines: ["Vitamin D · 400 IU", "Infants' Tylenol · 160 mg / 5 ml"])
        checkAFullLogFits(medicines: ["Vitamin D · 400 IU", "Infants' Tylenol · 160 mg / 5 ml", "Children's Motrin · 100 mg / 5 ml"])
    }

    private func checkAFullLogFits(medicines: [String], line: UInt = #line) {
        let essay = String(repeating: "She was fussy after the bottle and again at bath time. ", count: 200)
        let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 23, minute: 58))!
        var entries: [LogEntry] = []
        for hour in 0..<(24 * 15) {
            let at = evening.addingTimeInterval(-Double(hour) * 3600)
            entries.append(looseEntry(.bottle, at: at) { $0.amountML = 96 })
            entries.append(looseEntry(.nursing, at: at, until: at.addingTimeInterval(1500)) { $0.note = essay })
            entries.append(looseEntry(.sleep, at: at.addingTimeInterval(-3000), until: at.addingTimeInterval(-1200)))
            for kind in [EntryKind.note, .milestone, .medicine, .temperature, .vaccine, .checkup, .growth, .tummyTime, .solid] {
                entries.append(looseEntry(kind, at: at.addingTimeInterval(-60), until: kind == .tummyTime ? at.addingTimeInterval(600) : nil) {
                    ($0.note, $0.label, $0.temperatureC, $0.weightGrams) = (essay, medicines[hour % medicines.count], 38.4, 4000)
                })
            }
        }
        for stage in Guidance.stages {
            let birth = Calendar.current.date(byAdding: .day, value: -stage.ageDays.lowerBound, to: evening)!
            for region in HelpRegion.allCases {
                let data = AskContext.build(babyName: "Mina", birthDate: birth, entries: entries, unit: .milliliters, now: evening, in: region)
                XCTAssertLessThan(AskContext.prompt(data: data, after: [(essay, essay), (essay, essay), (essay, essay)], emergency: true).count, 10_700, "\(stage.id), \(region)", line: line)
            }
        }
    }
}
