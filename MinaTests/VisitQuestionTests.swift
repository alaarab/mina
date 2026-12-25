import CoreData
import XCTest
@testable import Mina

/// A question for the pediatrician: a note with a mark on it, still there at the visit.
final class VisitQuestionTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: at(1, 0, month: 6), in: context)
    }

    private func at(_ day: Int, _ hour: Int, month: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    @discardableResult
    private func log(_ kind: EntryKind, _ date: Date, note: String = "", label: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: date)
        (draft.note, draft.label) = (note, label)
        return try logbook.add(draft, to: baby, in: context)
    }

    @discardableResult
    private func ask(_ question: String, _ date: Date, _ mark: VisitMark = .open) throws -> LogEntry { try log(.note, date, note: question, label: mark.rawValue) }

    private func open() throws -> [LogEntry] { try context.fetch(VisitQuestion.request(for: baby, marked: [.open])) }

    // MARK: The mark

    func testOnlyAMarkedNoteIsAQuestion() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        try log(.note, at(2, 4), note: VisitMark.open.rawValue)
        try log(.medicine, at(2, 5), label: VisitMark.open.rawValue)
        // From a version that has more kinds.
        let newer = try log(.note, at(2, 6), label: VisitMark.open.rawValue)
        newer.kindRaw = "allergy"
        XCTAssertEqual(try open(), [question])
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).filter { $0.visitMark != nil }, [question])
    }

    func testARowSaysThatItIsOne() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        question.loggedBy = "Alex"
        XCTAssertEqual(question.title(unit: .ounces), "Is the rash normal?")
        XCTAssertEqual(question.subtitle, "For the next visit · by Alex")
        question.label = nil
        XCTAssertEqual(question.subtitle, "by Alex")
        question.label = "nobody's mark"
        XCTAssertEqual(question.subtitle, "by Alex")
    }

    func testAnsweredWithATapAndBack() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        try logbook.setAnswered(true, question, in: context)
        XCTAssertEqual(question.visitMark, .answered)
        XCTAssertEqual(try open(), [])
        try logbook.write(" Yes. Come back if it spreads.\n", before: "", under: question, in: context)
        XCTAssertEqual(question.note, "Is the rash normal?\nThe doctor said: Yes. Come back if it spreads.")
        XCTAssertEqual(VisitQuestion.words(question), "Is the rash normal?")
        XCTAssertEqual(VisitQuestion.parts(of: question.note ?? "").said, "Yes. Come back if it spreads.")

        try logbook.setAnswered(false, question, in: context)
        XCTAssertEqual(try open(), [question])
        XCTAssertEqual(VisitQuestion.words(question), "Is the rash normal?\nThe doctor said: Yes. Come back if it spreads.", "asked again, with the last answer")
        try logbook.write("", before: "Yes. Come back if it spreads.", under: question, in: context)
        XCTAssertEqual(question.note, "Is the rash normal?")
    }

    func testNoWordsAreLost() throws {
        for (question, said) in [("Iron?", "1 ml\nwith food"), ("One\n\nTwo", "Both fine"), ("Iron?", "a\nThe doctor said: b"), ("The doctor said: iron. How much?", "1 ml")] {
            let parts = VisitQuestion.parts(of: VisitQuestion.note(asking: question, said: said))
            XCTAssertEqual([parts.question, parts.said], [question, said])
        }
        let own = try ask("The doctor said: iron. How much?", at(2, 3))
        XCTAssertEqual(VisitQuestion.words(own), "The doctor said: iron. How much?")
        try logbook.setAnswered(true, own, in: context)
        XCTAssertEqual(VisitQuestion.words(own), "The doctor said: iron. How much?")
    }

    func testAPictureAloneCanBeTheQuestion() throws {
        var draft = EntryDraft(kind: .note, startedAt: try at(2, 3))
        draft.label = VisitMark.open.rawValue
        draft.photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        let question = try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(VisitQuestion.words(question), "About the photo in Mina")
        try logbook.write("Baby acne", before: "", under: question, in: context)
        XCTAssertEqual(question.note, "About the photo\nThe doctor said: Baby acne")
        XCTAssertEqual(VisitQuestion.words(question), "About the photo")
        XCTAssertEqual(question.photo, Data([1, 2]))
    }

    // MARK: Two parents

    /// Both are in the room, and both write.
    func testWhatBothParentsWroteStays() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        try logbook.write("Yes", before: "", under: question, in: context)
        try logbook.write("Come back in a week", before: "", under: question, in: context)
        XCTAssertEqual(VisitQuestion.parts(of: question.note ?? "").said, "Yes\nCome back in a week")
        try logbook.write("Come back in two weeks", before: "Yes\nCome back in a week", under: question, in: context)
        XCTAssertEqual(VisitQuestion.parts(of: question.note ?? "").said, "Come back in two weeks")
    }

    func testAQuestionThePartnerDeleted() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        try logbook.delete(question, in: context)
        XCTAssertThrowsError(try logbook.setAnswered(true, question, in: context))
        XCTAssertThrowsError(try logbook.write("Yes", before: "", under: question, in: context))
    }

    /// The shared log can have the note already, from before it was marked or answered.
    func testTheMarkComesAlongIntoTheSharedLog() throws {
        let shared = try logbook.createBaby(name: "Mina", birthDate: at(1, 0, month: 6), in: context)
        func pair(_ theirs: VisitMark?, _ mine: VisitMark?, said: String = "") throws -> LogEntry {
            let own = try log(.note, at(2, 3), note: VisitQuestion.note(asking: "Is the rash normal?", said: said), label: mine?.rawValue ?? "")
            var draft = EntryDraft(kind: .note, startedAt: try at(2, 3))
            (draft.note, draft.label) = ("Is the rash normal?", theirs?.rawValue ?? "")
            let copy = try logbook.add(draft, to: shared, in: context)
            copy.id = own.id
            return copy
        }
        let marked = try pair(nil, .open), answered = try pair(.open, .answered, said: "Yes"), theirs = try pair(.answered, .open), plain = try pair(nil, nil)
        try context.save()
        try logbook.merge(baby, into: shared, in: context)
        XCTAssertEqual([marked, answered, theirs, plain].map(\.visitMark), [.open, .answered, .answered, nil])
        XCTAssertEqual(answered.note, "Is the rash normal?\nThe doctor said: Yes")
        XCTAssertEqual(logbook.entries(for: shared, from: .distantPast, in: context).count, 4)
    }

    // MARK: Where they come up

    private func report(_ questions: [LogEntry]) throws -> ReportContent {
        let now = try at(20, 12), entries = logbook.entries(for: baby, from: try at(10, 0), in: context)
        return ReportContent(babyName: "Mina", birthDate: baby.birthDate, age: "", stats: Array(TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar).suffix(8)),
                             entries: entries, growth: [], milestones: [], unit: .milliliters, questions: questions, now: now, calendar: calendar)
    }

    func testTheReportStartsWithThemInTheOrderTheyWereThoughtOf() throws {
        try ask("Is the rash normal?", at(2, 3))   // before the report's two weeks
        try ask("Vitamin D?", at(19, 3))
        let answered = try ask("Tummy time?", at(18, 3), .answered)
        try logbook.write("A little each day", before: "", under: answered, in: context)
        try log(.note, at(19, 5), note: "Smiled at the cat")
        let report = try report(open())
        let questions = try XCTUnwrap(report.questions)
        XCTAssertEqual(questions.title, "Questions for this visit")
        XCTAssertEqual(questions.lines.map { $0.components(separatedBy: ": ").last }, ["Is the rash normal?", "Vitamin D?"])
        let notes = try XCTUnwrap(report.sections.first { $0.title.hasPrefix("Notes and") }).lines.joined(separator: "|")
        XCTAssertFalse(notes.contains("Vitamin D?"), "printed once")
        XCTAssertTrue(notes.contains("Smiled at the cat"))
        XCTAssertTrue(notes.contains("Tummy time?\nThe doctor said: A little each day"))
    }

    func testAReportWithoutQuestionsIsAsBefore() throws {
        try log(.note, at(19, 5), note: "Smiled at the cat")
        XCTAssertNil(try report(open()).questions)
    }

    func testALongListSaysThatThereIsMore() throws {
        for hour in 0..<23 { try ask("Question \(hour)", at(19, hour)) }
        let lines = try XCTUnwrap(VisitQuestion.reportSection(open())).lines
        XCTAssertEqual(lines.count, 21)
        XCTAssertTrue(lines[0].hasSuffix("Question 0"))
        XCTAssertEqual(lines.last, "and 3 more, in Mina")
    }

    func testTheVisitTheyAreFor() throws {
        func next(_ now: Date, done: Set<String> = []) -> String? {
            VisitQuestion.nextVisit(birthDate: baby.birthDate, now: now, calendar: calendar) { done.contains($0.id) }?.id
        }
        XCTAssertEqual(try next(at(2, 9, month: 6)), "checkup-3d")
        XCTAssertEqual(try next(at(5, 9, month: 6), done: ["checkup-3d"]), "checkup-1m")
        XCTAssertEqual(try next(at(14, 23, month: 8)), "checkup-2m", "two weeks late")
        XCTAssertEqual(try next(at(20, 9, month: 8)), "checkup-4m", "had, and never ticked")
        XCTAssertNil(VisitQuestion.nextVisit(birthDate: nil) { _ in false })
        XCTAssertNil(VisitQuestion.nextVisit(birthDate: try at(1, 0, month: 6), now: try at(1, 0, month: 6).addingTimeInterval(5 * 365 * 86_400)) { _ in false })
    }

    func testTodayHasALineOnTheDayOfTheVisitOnly() throws {
        let now = try at(20, 15)
        func line() -> String? {
            TodayFacts(baby: baby, now: now, logbook: logbook, in: context).visitLine(among: logbook.entries(for: baby, from: calendar.startOfDay(for: now).addingTimeInterval(-86_400), in: context))
        }
        let question = try ask("Is the rash normal?", at(2, 3))
        XCTAssertNil(line())
        try log(.checkup, at(19, 10), label: "Weight check")
        XCTAssertNil(line(), "that was yesterday")
        try log(.checkup, at(20, 10), label: "4-month checkup")
        XCTAssertEqual(line(), "4-month checkup today: 1 question for the pediatrician")
        try ask("Vitamin D?", at(20, 9))
        XCTAssertEqual(line(), "4-month checkup today: 2 questions for the pediatrician")
        for entry in try open() { try logbook.setAnswered(true, entry, in: context) }
        XCTAssertNil(line())
        XCTAssertEqual(question.visitMark, .answered)
    }

    /// Two years of log would otherwise be searched on every day without a visit.
    func testNothingIsCountedOnADayWithoutAVisit() throws {
        try log(.bottle, at(20, 10))
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        XCTAssertNil(VisitQuestion.todaysLine(among: entries, now: try at(20, 15), calendar: calendar) { XCTFail("counted"); return 1 })
    }

    // MARK: A partner on 1.1.1

    /// Copies of what 1.1.1 (31d8d35) does when a note is saved in its editor: `EntryDraft.init(entry:)`
    /// takes the label along, no field shows it for a note, and `apply` writes all of it back.
    private func savedOn111(_ entry: LogEntry, note: String) {
        let label = (entry.label ?? "").trimmingCharacters(in: .whitespaces), text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.kindRaw = (EntryKind(rawValue: entry.kindRaw ?? "") ?? .note).rawValue
        (entry.label, entry.note) = (label.isEmpty ? nil : label, text.isEmpty ? nil : text)
    }

    func testAnEditOn111KeepsTheMarkAndTheAnswer() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        savedOn111(question, note: "Is the rash on her cheek normal?")
        XCTAssertEqual(try open(), [question])
        try logbook.write("Yes", before: "", under: question, in: context)
        // That parent reads the answer, being in the note, and adds to it there.
        savedOn111(question, note: (question.note ?? "") + ", says Alex")
        XCTAssertEqual(question.visitMark, .answered)
        XCTAssertEqual(VisitQuestion.parts(of: question.note ?? "").said, "Yes, says Alex")
    }

    /// The words are in logs and files, on both phones, and can't be changed any more.
    func testTheMarkIsTheSameInEveryVersion() {
        XCTAssertEqual([VisitMark.open.rawValue, VisitMark.answered.rawValue], ["For the next visit", "Answered"])
        XCTAssertEqual(VisitQuestion.note(asking: "A", said: "B"), "A\nThe doctor said: B")
    }

    func testABackupAndASpreadsheetHaveIt() throws {
        let question = try ask("Is the rash normal?", at(2, 3))
        try logbook.write("Yes", before: "", under: question, in: context)
        try ask("Vitamin D?", at(3, 3))
        let file = try Backup.exportData(baby: baby, in: context)
        XCTAssertTrue(String(decoding: try Backup.csvData(baby: baby, in: context), as: UTF8.self).contains(",For the next visit,"))
        let other = try logbook.createBaby(name: "Mina", birthDate: at(1, 0, month: 6), in: context)
        XCTAssertEqual(try Backup.importData(file, into: other, in: context), 2)
        let back = logbook.entries(for: other, from: .distantPast, in: context)
        XCTAssertEqual(back.map(\.visitMark), [.open, .answered])
        XCTAssertEqual(back.map(VisitQuestion.words), ["Vitamin D?", "Is the rash normal?"])
    }
}
