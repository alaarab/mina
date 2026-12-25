import CoreData
import Foundation

/// What the AAP's pages say about a newborn's weight, held against what she was
/// born with: the one rule for the sheet it is typed on, the rows and lists that
/// show it later, Siri, Ask and the report. Mina had every weight, and the Guide's
/// "not back to birth weight by 2 weeks" stood on a page nobody had open.
///
/// The pages say nothing about two scales, or a baby weighed in her clothes. So
/// nothing here allows for them, and what is said is said of "these two weights".
/// Pages read December 25, 2026.
struct WeightAdvice: Equatable {
    /// "5% under birth weight", beside the weight in a list.
    let brief: String
    /// The birth weight, or whichever it is held against.
    let birth: String
    /// What the pages say to that, and whom they say to call.
    let advice: String
    let isCall: Bool
    /// Close enough to the limits of the first weeks for Today to say it as well.
    let isForToday: Bool
    private let place: String

    /// Whole sentences, for where nothing else says what this is about.
    var text: String { "By these two weights she is \(place).\(advice.isEmpty ? "" : " " + advice)" }

    /// The dash in "8–10%" isn't read as "to".
    var spoken: String { text.replacingOccurrences(of: "–", with: " to ") }

    /// Nil without a birth weight from before it, and from four weeks for one that isn't below it.
    init?(grams: Double, on date: Date, birth: BirthWeight?, birthDate: Date?, unit: BodyUnit = Prefs.bodyUnit, calendar: Calendar = .current) {
        guard let birth, let birthDate, grams > 0, birth.at < date, let then = Measure.weight(grams: birth.grams, unit: unit) else { return nil }
        let days = ChildAge.days(birthDate: birthDate, on: date, calendar: calendar)
        let against = birth.isFromHerBirthday ? "her birth weight, \(then)" : "the \(then) logged the day after she was born"
        let short = birth.isFromHerBirthday ? "birth weight" : "her weight the day after birth"
        // By the day after she can have lost some already, so good news leaves that open.
        let mayBeMore = birth.isFromHerBirthday ? "" : "If she was heavier at birth, add that weight on her birthday."
        self.birth = then

        guard birth.isMore(than: grams) else {
            guard days < 28 else { return nil }
            let word = grams - birth.grams > Measure.gramsPerOunce / 2 ? "above" : "back to"
            (place, brief, advice, isCall, isForToday) = ("\(word) \(against)", "\(word) \(short)", mayBeMore, false, false)
            return
        }
        // To a tenth, or exactly 10% can come out as a hair more than that.
        let lost = ((birth.grams - grams) / birth.grams * 1000).rounded() / 10
        let amount = lost > 10 && lost < 10.5 ? "more than 10%" : lost < 1 ? "less than 1%" : "\(Int(lost.rounded()))%"
        brief = "\(amount) under \(short)"
        place = "\(days >= 14 ? "still " : "")\(amount) under \(against)"
        isCall = days >= 14 || lost > 10
        isForToday = days >= 14 || lost > 8
        if days >= 14 {
            // "By two weeks of age, your baby is under their birth weight … Inadequate weight gain is one of the strongest signs that a baby is not
            // getting enough milk."; under "Contact Doctor Within 24 Hours": "Does not seem to be gaining enough weight"
            advice = "By 2 weeks she should be back to it: call her pediatrician within 24 hours."
        } else if lost > 10 {
            // "A well-nourished newborn should: Lose no more than 8%-10% of their birth weight in the first few days after birth"
            // Whom to call is on the page of warning signs, and not how soon: "Contact your baby's pediatrician"
            advice = "Newborns should lose no more than 8–10%: call her pediatrician."
        } else {
            // "All newborns lose weight during the first 7 days. Beginning once they are about 5 days old, they should start gaining weight steadily.
            // Then, by about 2 weeks of age, they should be back at their original birth weight."; under "Contact Doctor Within 24 Hours": "Does not
            // seem to be gaining weight by day 5"
            let first = days >= 5 ? "Newborns start gaining at about 5 days old, and should be back to their birth weight by 2 weeks. If she isn't gaining yet, call her pediatrician within 24 hours."
                : lost > 8 ? "That is at the edge: newborns should lose no more than 8–10%. If you aren't sure, ask her pediatrician."
                : "\(birth.isFromHerBirthday ? "That is expected: newborns" : "Newborns") lose up to 8–10% in the first days, and start gaining at about 5 days old."
            advice = mayBeMore.isEmpty ? first : first + " " + mayBeMore
        }
    }

    /// How long Today says it, in days: ours, and in no source. She is weighed again within days when she has lost this much, and a week
    /// later a newborn weighs something else.
    static let daysOnToday = 7

    /// The line on Today, from her newest weight: a newer one that says otherwise takes it away, and so does a week.
    /// Not past six months: a child of two who weighs 3 kg is a slip of the finger.
    static func onToday(_ weight: LoggedWeight?, birthDate: Date?, now: Date, calendar: Calendar = .current) -> String? {
        guard let weight, let birthDate, ChildAge.days(birthDate: birthDate, on: now, calendar: calendar) < 183,
              let advice = WeightAdvice(grams: weight.grams, on: weight.at, birth: weight.birth, birthDate: birthDate, calendar: calendar), advice.isForToday else { return nil }
        let since = ChildAge.days(birthDate: weight.at, on: now, calendar: calendar)
        guard (0..<daysOnToday).contains(since) else { return nil }
        let when = since == 0 ? "today" : since == 1 ? "yesterday" : "on \(weight.at.formatted(.dateTime.weekday(.wide)))"
        return "Weighed \(when): \(advice.brief). \(advice.advice)"
    }

    /// The line under a weight in the log. Whom to call is only under her newest,
    /// and only while that is still taken for what she weighs: once she has been
    /// weighed again, it isn't news.
    static func line(for entry: LogEntry, newest: LoggedWeight?, birthDate: Date?, now: Date = .now) -> (text: String, isCall: Bool)? {
        guard entry.kind == .growth, let at = entry.startedAt, let advice = WeightAdvice(grams: entry.weightGrams, on: at, birth: newest?.birth, birthDate: birthDate) else { return nil }
        let isCall = advice.isCall && newest?.at == at && ChildAge.days(birthDate: at, on: now) <= Goals.daysAWeightHolds
        return (advice.brief.prefix(1).uppercased() + advice.brief.dropFirst() + (isCall ? ": call her pediatrician" : ""), isCall)
    }

    /// For a row, which has only the entry. Nothing is looked up for anything but a weight.
    static func line(for entry: LogEntry, now: Date = .now) -> (text: String, isCall: Bool)? {
        guard entry.kind == .growth, entry.weightGrams > 0, let baby = entry.baby, let context = entry.managedObjectContext else { return nil }
        return line(for: entry, newest: Logbook.shared.latestWeight(for: baby, in: context), birthDate: baby.birthDate, now: now)
    }
}
