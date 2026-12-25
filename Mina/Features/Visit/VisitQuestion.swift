import CoreData
import Foundation

/// A question for the pediatrician, thought of at 3 AM and forgotten at the visit: a
/// note with a mark on it (`VisitMark`), so it syncs, is backed up and goes with her log
/// like any note.
///
/// What the doctor said is written under the question, in the note's own words. In a
/// column of its own, a parent on 1.1.1 would never see it.
enum VisitQuestion {
    private static let answerStart = "The doctor said: "

    static func request(for baby: Baby, marked marks: [VisitMark] = [.open, .answered]) -> NSFetchRequest<LogEntry> {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND label IN %@", baby, EntryKind.note.rawValue, marks.map(\.rawValue))
        return request
    }

    // MARK: Words

    /// A note that only starts that way is all question: a parent can begin one with those words.
    static func parts(of note: String) -> (question: String, said: String) {
        guard let start = note.range(of: "\n" + answerStart) else { return (note, "") }
        return (String(note[..<start.lowerBound]), String(note[start.upperBound...]))
    }

    static func note(asking question: String, said: String) -> String {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        // A picture can be the whole question.
        return said.isEmpty ? question : (question.isEmpty ? "About the photo" : question) + "\n" + answerStart + said
    }

    /// What is asked, for a list and for paper. One asked again comes with what the doctor said last time.
    static func words(_ entry: LogEntry) -> String {
        let note = (entry.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let words = entry.visitMark == .answered ? parts(of: note).question : note
        return !words.isEmpty ? words : entry.hasPhoto ? "About the photo in Mina" : "Note"
    }

    // MARK: Where they come up

    /// First in the report, in the order they were thought of. `questions` are newest first, like every list of entries.
    static func reportSection(_ questions: [LogEntry], limit: Int = 20) -> ReportContent.Section? {
        guard !questions.isEmpty else { return nil }
        var lines = questions.reversed().prefix(limit).map { "\(($0.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)): \(words($0))" }
        if questions.count > limit { lines.append("and \(questions.count - limit) more, in Mina") }
        return ReportContent.Section(title: "Questions for this visit", lines: lines)
    }

    /// The visit they are for: the first one not ticked off. One two weeks late was
    /// missed, or had and never ticked, and the questions are for the one after it.
    /// How long to wait is ours.
    static func nextVisit(birthDate: Date?, now: Date = .now, calendar: Calendar = .current, isDone: (CareSchedule.Item) -> Bool) -> CareSchedule.Item? {
        guard let birthDate, let earliest = calendar.date(byAdding: .day, value: -14, to: calendar.startOfDay(for: now)) else { return nil }
        return CareSchedule.items.first { $0.kind == .checkup && $0.due(from: birthDate, calendar: calendar) >= earliest && !isDone($0) }
    }

    /// Under "Visits & vaccines" in the Guide: which one is next, and what a parent wants to
    /// ask there. The date is counted from her birthday, not when it is booked for.
    static func card(next: CareSchedule.Item?, birthDate: Date?, questions: Int, calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        (style.calendar, style.timeZone) = (calendar, calendar.timeZone)
        let visit = next.flatMap { next in birthDate.map { "Next: \(next.title), around \(next.due(from: $0, calendar: calendar).formatted(style))" } }
        let asks = questions > 0 ? "\(Format.count(questions, "question")) to ask" : nil
        return visit.map { [$0, asks].compactMap { $0 }.joined(separator: " · ") } ?? asks ?? "Dates from her birthday"
    }

    /// Today's line on the day of a visit in the log. `entries` are Today's own, so the
    /// questions are only counted on a day that has one.
    static func todaysLine(among entries: [LogEntry], now: Date, calendar: Calendar = .current, count: () -> Int) -> String? {
        guard let visit = entries.last(where: { $0.kind == .checkup && $0.startedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false }) else { return nil }
        let questions = count()
        return questions == 0 ? nil : "\(visit.title(unit: .ounces)) today: \(Format.count(questions, "question")) for the pediatrician"
    }
}

extension Logbook {
    /// From the list, with one tap, and back with another. What the doctor said stays.
    func setAnswered(_ isAnswered: Bool, _ question: LogEntry, in context: NSManagedObjectContext) throws {
        try requireEntry(question)
        var draft = EntryDraft(entry: question)
        draft.label = (isAnswered ? VisitMark.answered : .open).rawValue
        try update(question, to: draft, in: context)
    }

    /// `before` is what was written there when the parent began. Both can be in the room,
    /// each writing on their own phone, and then both stay.
    func write(_ said: String, before: String, under question: LogEntry, in context: NSManagedObjectContext) throws {
        try requireEntry(question)
        var draft = EntryDraft(entry: question)
        let now = VisitQuestion.parts(of: draft.note), mine = said.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTheirsToo = now.said != before && !now.said.isEmpty && now.said != mine && !mine.isEmpty
        draft.note = VisitQuestion.note(asking: now.question, said: isTheirsToo ? now.said + "\n" + mine : mine)
        draft.label = VisitMark.answered.rawValue
        try update(question, to: draft, in: context)
    }
}
