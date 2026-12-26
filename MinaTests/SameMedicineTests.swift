import CoreData
import XCTest
@testable import Mina

/// One parent logs "Tylenol", the other looks for "acetaminophen", reads that
/// there is nothing, and gives a second dose.
final class SameMedicineTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// Six in the evening, so that the day has room before and after.
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mia", birthDate: evening.addingTimeInterval(-120 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    @discardableResult
    private func log(_ label: String, kind: EntryKind = .medicine, minutes: Double = 0, by phone: String? = nil, note: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: evening.addingTimeInterval(minutes * 60))
        (draft.label, draft.note) = (label, note)
        let entry = try logbook.add(draft, to: baby, in: context)
        if let phone { entry.deviceID = phone }
        entry.createdAt = entry.startedAt
        try context.save()
        return entry
    }

    // MARK: History's search

    private func found(_ query: String, _ filter: HistoryFilter = .all) throws -> Set<LogEntry> {
        let request = LogEntry.request()
        request.predicate = HistoryFilter.predicate(baby: baby, filter: filter, query: query)
        return Set(try context.fetch(request))
    }

    func testSearchFindsAMedicineUnderAnyOfItsNames() throws {
        let fever: Set = [try log("Tylenol · 2.5 ml"), try log("acetaminophen", minutes: 300), try log("infant Panadol 2.5 ml", minutes: 600),
                          try log("Gave paracetamol for teething", minutes: 900), try log("", kind: .temperature, minutes: 1200, note: "after Tylenol")]
        let other: Set = [try log("Children's Motrin", minutes: 60), try log("Advil · 1.25 ml", minutes: 700)]
        try log("Vitamin D · 400 IU", minutes: 90)
        for query in ["acetaminophen", "Paracetamol", "TYLENOL", "Feverall", "Tempra", "Actamin", "Panadol", "Tylenol®", " tylenol, ",
                      "Children's Tylenol", "infants’ tylenol", "infant tylenol", "baby Panadol"] {
            XCTAssertEqual(try found(query), fever, query)
        }
        for query in ["ibuprofen", "Motrin", "advil", "Infants' Advil"] { XCTAssertEqual(try found(query), other, query) }
        XCTAssertEqual(try found("acetaminophen teething").count, 1, "the other words still narrow it")
        XCTAssertEqual(try found("paracetamol", .health).count, 5)
        XCTAssertEqual(Set(fever.map { $0.title(unit: .ounces) }).count, 5, "each is shown as it was typed")
    }

    /// Whole names only: "temp" is on its way to "temperature", not to Tempra.
    func testAWordThatOnlyStartsLikeANameIsNotTheMedicine() throws {
        let dose = try log("Tylenol"), reading = try log("", kind: .temperature, minutes: 60, note: "temperature after her bath")
        XCTAssertEqual(try found("temp"), [reading])
        XCTAssertEqual(try found("temperature"), [reading])
        XCTAssertEqual(try found("tempra"), [dose])
        XCTAssertEqual(try found("panda"), [])
    }

    func testABabysOwnWordsAreStillLookedFor() throws {
        let note = try log("", kind: .note, note: "Infant class at ten")
        try log("", kind: .note, minutes: 60, note: "Class cancelled")
        XCTAssertEqual(try found("infant class"), [note], "left out only beside a medicine")
    }

    /// Nothing found is not nothing given.
    func testAnEmptySearchIsNoProofThatNoneWasGiven() {
        for query in ["tylenol", "Children's Motrin", "paracetamol 2.5 ml", "medicine"] {
            let text = HistoryFilter.all.emptyText(query: query, name: "Mia")
            XCTAssertEqual(text, "Nothing in Mia's log matches “\(query)”. That doesn't mean she had none: it may be under another name, or not logged. Ask whoever else looks after her.")
            XCTAssertEqual(HistoryFilter.health.emptyText(query: query, name: nil), "Nothing under Health matches “\(query)”. That doesn't mean she had none. Tap All to search everything.")
        }
        // A name Mina doesn't know is a word like any other, and this has to be true of it too.
        XCTAssertEqual(HistoryFilter.all.emptyText(query: "amoxicillin", name: nil), "Nothing matches “amoxicillin”. It may be logged in other words, or not at all. Try a word from a note, a medicine name, or who logged it.")
    }

    // MARK: Ask

    private func asked(now: Date) throws -> String {
        AskContext.build(babyName: "Mia", birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: now), unit: .milliliters, now: now)
    }

    /// "When did she last have Tylenol?", three weeks on. Vitamin D every day since had pushed it out.
    func testAskIsGivenTheLastDoseUnderEveryName() throws {
        try log("acetaminophen · 2.5 ml", minutes: -21 * 1440)
        try log("Tylenol · 2.5 ml", minutes: -30 * 1440)
        for day in 0..<30 { try log("Vitamin D · 400 IU", minutes: Double(day) * -1440 - 60) }
        let text = try asked(now: evening), line = try XCTUnwrap(text.components(separatedBy: "\n").first { $0.contains("Tylenol") }, text)
        XCTAssertTrue(line.contains("acetaminophen · 2.5 ml") && line.contains("(21d ago)"), line)
        for name in ["acetaminophen", "paracetamol", "Tylenol", "Panadol"] { XCTAssertTrue(line.contains(name), line) }
        XCTAssertFalse(text.contains("ibuprofen"), "none is logged, so there is nothing to say about it")
    }

    /// Two names for five doses, and a small model can't add up a list.
    func testAskIsGivenTheDosesOfADayCountedUnderBothNames() throws {
        for hour in 1...5 { try log(hour % 2 == 0 ? "Tylenol · 2.5 ml" : "acetaminophen", minutes: Double(hour) * -240) }
        try log("Motrin", minutes: -30)
        try log("Advil", minutes: -40 * 60)
        let lines = try asked(now: evening).components(separatedBy: "\n")
        XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("acetaminophen/") }).contains("5 logged in 24 hours, last acetaminophen, "), lines.joined(separator: "\n"))
        XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("ibuprofen/") }).contains("1 logged in 24 hours, last Motrin, "))
    }

    func testAskCountsTheAccentedAliasAndGivesItsTime() throws {
        try log("Tylenol", minutes: -600)
        let latest = try log("Paracétamol", minutes: -375)
        let lines = try asked(now: evening.addingTimeInterval(-6 * 3600)).components(separatedBy: "\n")
        let line = try XCTUnwrap(lines.first { $0.hasPrefix("acetaminophen/") })
        XCTAssertTrue(line.contains("2 logged in 24 hours, last Paracétamol"), line)
        let at = try XCTUnwrap(latest.startedAt)
        XCTAssertTrue(line.contains(at.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())), line)
    }

    func testAskIsToldThatAnEmptyLogIsNoProof() throws {
        XCTAssertTrue(try asked(now: evening).contains("No medicine is logged. That isn't proof that none was given."))
    }

    // MARK: "Did you both log this?"

    private func pairs() -> [LikelyDuplicate] { LikelyDuplicate.find(in: logbook.entries(for: baby, from: .distantPast, in: context)) }

    func testADoseUnderTwoNamesIsAskedAbout() throws {
        try log("Tylenol · 2.5 ml", by: "Dad")
        try log("acetaminophen", minutes: 3, by: Prefs.deviceID)
        // Given with it, and in the way: any third entry of a kind used to end the question.
        try log("Vitamin D · 400 IU", minutes: 4, by: Prefs.deviceID)
        let question = try XCTUnwrap(pairs().first)
        XCTAssertEqual(pairs().count, 1)
        XCTAssertEqual([question.first.label, question.second.label], ["Tylenol · 2.5 ml", "acetaminophen"])
    }

    func testTheSameNameWrittenTwoWaysIsAskedAbout() throws {
        for (day, (one, other)) in [("Vitamin D", "vitamin d · 400 IU"), ("Infants' Tylenol 2.5 ml", "tylenol · 2.5ml"), ("Children’s Motrin", "Advil"), ("Gripe water", "gripe water")].enumerated() {
            try log(one, minutes: Double(day) * 1440, by: "Dad")
            try log(other, minutes: Double(day) * 1440 + 2, by: "Mom")
        }
        XCTAssertEqual(pairs().count, 4)
    }

    /// A wrong yes deletes a dose she was given. `LateDoseTests` has different amounts, and later in the hour.
    func testWhatMayNotBeTheSameDoseIsNotAskedAbout() throws {
        for (day, (one, other)) in [("Tylenol", "Motrin"), ("Tylenol Cold", "acetaminophen"), ("Tylenol", "Vitamin D"),
                                    ("", ""), ("2.5 ml", "2.5 ml"), ("Tylenol and Motrin", "Tylenol")].enumerated() {
            try log(one, minutes: Double(day) * 1440, by: "Dad")
            try log(other, minutes: Double(day) * 1440 + 2, by: "Mom")
        }
        XCTAssertEqual(pairs().map { [$0.first.label, $0.second.label] }, [])
        try log("Tylenol", minutes: 20_000, by: "Dad")
        try log("acetaminophen", minutes: 20_060, by: "Mom")
        XCTAssertEqual(pairs().count, 0, "an hour on")
        try log("Vitamin D", minutes: 30_000, by: "Dad")
        try log("Vitamin D", minutes: 30_002, by: "Mom")
        try log("Vitamin D", minutes: 30_030, by: "Dad")
        XCTAssertEqual(pairs().count, 0, "a third one near, and there is no saying which two")
    }

    /// The sheet promises that the other entry gets what only this one says.
    func testSameOneKeepsTheDoseAndTheNameAsItWasTyped() throws {
        let theirs = try log("Tylenol", by: "Dad")
        try log("acetaminophen · 2.5 ml", minutes: 3, by: Prefs.deviceID, note: "for her shots")
        let kept = try logbook.keepFirst(of: try XCTUnwrap(pairs().first), in: context)
        XCTAssertEqual(theirs.label, "Tylenol · 2.5 ml")
        XCTAssertEqual(theirs.note, "for her shots")
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(theirs.label, "Tylenol")
        XCTAssertEqual(pairs().count, 1)
    }

    func testTheQuestionSaysThatTwoDosesStayTwo() throws {
        try log("Tylenol", by: "Dad")
        try log("acetaminophen", minutes: 3, by: "Mom")
        try log("", kind: .bath, by: "Dad")
        try log("", kind: .bath, minutes: 3, by: "Mom")
        let questions = pairs().compactMap(DuplicateQuestion.init)
        XCTAssertEqual(questions.count, 2)
        for question in questions {
            XCTAssertEqual(question.explanation.contains("If you each gave her a dose, or aren't sure, choose “Both happened”."), question.pair.first.kind == .medicine, question.explanation)
            XCTAssertTrue(question.explanation.contains("“Same one” deletes yours"))
        }
    }

    // MARK: Siri, Shortcuts and Spotlight

    func testSiriAndSpotlightFindItUnderAnyName() throws {
        let dose = LogEntryEntity(entry: try log("Tylenol · 2.5 ml"), unit: .ounces), vitamin = LogEntryEntity(entry: try log("Vitamin D"), unit: .ounces)
        for name in ["tylenol", "acetaminophen", "Paracetamol", "children's Panadol", "medicine"] { XCTAssertTrue(dose.matches(name), name) }
        for name in ["ibuprofen", "temp"] { XCTAssertFalse(dose.matches(name), name) }
        XCTAssertFalse(vitamin.matches("tylenol"))
        XCTAssertTrue(Set(dose.searchKeywords).isSuperset(of: ["Medicine", "acetaminophen", "paracetamol"]))
        XCTAssertFalse(dose.searchKeywords.contains("ibuprofen") || vitamin.searchKeywords.contains("acetaminophen"))
        XCTAssertEqual(dose.summary, "Tylenol · 2.5 ml")
    }

    // MARK: The medicine sheet

    /// Whatever it is called here, the sheet shows when it was last logged, and as what.
    func testTheSheetFindsTheLastEntryUnderAnyName() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: evening, in: context)
        try log("Tylenol · 2.5 ml", minutes: -600)
        let last = try log("Paracetamol 2.5 ml", minutes: -40, by: "Dad"), vitamin = try log("Vitamin D · 400 IU", minutes: -30)
        func newest(_ name: String, for baby: Baby?) -> LogEntry? { MedicineName.entries(of: name, for: baby, in: context).first }
        XCTAssertEqual(newest("infant tylenol", for: baby), last)
        XCTAssertEqual(newest(" vitamin d ", for: baby), vitamin)
        // Not the dose from ten hours ago, for a newer one with more words around it.
        let teething = try log("Gave tylenol for teething", minutes: -20)
        XCTAssertEqual(newest("acetaminophen", for: baby), teething)
        for name in ["", "Motrin", "tyl", "2.5"] { XCTAssertNil(newest(name, for: baby), name) }
        XCTAssertNil(newest("Tylenol", for: olivia))
        XCTAssertNil(newest("Tylenol", for: nil))
        try logbook.delete(teething, in: context)
        let tomorrow = evening.addingTimeInterval(86_400)
        XCTAssertEqual(MedicineName.notice("Tylenol", at: tomorrow, for: baby, in: context, now: tomorrow)?.text, "Last logged 1 day ago: Paracetamol 2.5 ml, yesterday at \(Format.time(last.startedAt!)).")
        last.loggedBy = "Dad"
        XCTAssertEqual(MedicineName.notice("Tylenol", at: tomorrow, for: baby, in: context, now: tomorrow)?.text, "Last logged 1 day ago: Paracetamol 2.5 ml, yesterday at \(Format.time(last.startedAt!)) by Dad.")
    }

    // MARK: The table

    func testEachNameIsInTheTableOnce() {
        let names = Medicines.all.flatMap(\.names)
        XCTAssertEqual(Set(names.map { $0.lowercased() }).count, names.count)
        XCTAssertEqual(names.count, 10)
        for name in names { XCTAssertEqual(name.filter(\.isLetter), name, "a name is one word, or no word in the log is it") }
    }
}
