import SwiftUI

/// The Guide's lines on the color of her stool and on blood in it, under a note that has
/// one: "white poop" can be her liver, and Mina took it down without a word.
///
/// Only the colors the AAP's page names: "The only colors that may relate to disease are red, black and white."
/// It says what the Guide says and stops nobody from saving. No line isn't good news: the words are only a way in.
enum StoolAdvice {
    /// `diaper` is what the note is about, if it is a diaper's. Without a birthday she may be a newborn.
    static func lines(for note: String, diaper: DiaperKind? = nil, names: [String] = [], birthDate: Date?, on date: Date, in region: HelpRegion = .current) -> [String] {
        let note = withoutNames(names, in: note.replacingOccurrences(of: "\u{2019}", with: "'"))
        let ageDays = birthDate.map { ChildAge.days(birthDate: $0, on: date) }
        // "For the first few days after birth, your baby's first bowel movements will be a substance known as meconium. This thick black or dark green substance …"
        let isMeconium = ageDays.map { $0 < 4 } ?? false
        let isAboutStool = diaper == .dirty || diaper == .both
        // From six months on stools take the color of what she eats, and the page's pale yellow is a baby's.
        let stage = birthDate.map { Guidance.stage(birthDate: $0, on: date) }, isOlder = stage?.startMonth != nil
        let hasColor = has(pale, in: note, isAboutStool) || !isOlder && has(paleYellow, in: note, isAboutStool) || has(red, in: note, isAboutStool, then: "|" + traces) || !isMeconium && has(black, in: note, isAboutStool)
        // "Newborn girls may have a small spot of blood in the diaper, also usually in the first week after birth"; "After that time, however,
        // the presence of actual blood in the urine or a bloody spot on the diaper is never normal, and your pediatrician should be notified."
        let isFirstWeek = ageDays.map { $0 < 7 } ?? false, isAboutDiaper = diaper != nil || matches(#"\bdiapers?\b"#, note)
        let hasBlood = matches(bloodInStool, note) || (isAboutStool || !isFirstWeek && isAboutDiaper) && matches(blood, note) && !matches(elsewhere, note)
        let lines = region.whenToGetHelp(stage).filter { line in
            hasColor && line.contains("light gray") || hasBlood && matches(#"\bblood in ((the|her) )?stool"#, line)
        }
        // Not beside a line that says to call now.
        guard lines.isEmpty, isFirstWeek, matches(blood, note), matches(girls, note) || isAboutDiaper && !matches(elsewhere, note) else { return lines }
        return [region.text(Guidance.spotOfBlood)]
    }

    /// The color as the stool's, said in front of it, after it, or by itself in a dirty diaper's note.
    private static func has(_ color: String, in note: String, _ isAboutStool: Bool, then more: String = "") -> Bool {
        let after = stool + joined(0...8, by: linking) + #"[ ,:;(-]+"# + color + #"(?![\w-])(?=\s*($|[.,;:!?)/\n-]|("# + following + more + #")\b))"#
        if matches(none + color + joined(0...5, by: describing + more) + "[ ,-]+" + stool, note) || matches(after, note) { return true }
        // A sore bottom is red too, and is written down in the same place.
        guard isAboutStool, !matches(elsewhere, note) else { return false }
        return AskPatterns.replacing(#"\s*[.,;!?\n]\s*"#, with: "\n", in: note).components(separatedBy: "\n").contains { matches(after, "poop " + $0) }
    }

    // MARK: Words

    /// Not one to climb on.
    private static let stool = #"\b(poops?|poos?|(?<!\b(step|bar|foot|bath|kitchen|piano|off the|off a|off her|off his) )stools?|bms?|bowel movements?|poopy diapers?|dirty (diapers?|napp(y|ies))|meconium)\b"#
    /// "White or Light Gray"; pale and clay-colored are other words for it.
    private static let pale = #"\b(white(-?ish)?|whitish|gr[ae]y(-?ish)?|pale(?!,? yellow)|clay[- ]colou?red)"#
    /// "Babies with blocked bile ducts have stools that are light gray or pale yellow." Yellow by itself is what the Guide expects.
    private static let paleYellow = #"\bpale,? yellow(-?ish)?"#
    private static let red = #"\bred(dish|-?ish)?"#
    /// "Tarry or black-colored stool (not dark green)"
    private static let black = #"\b(black(-?ish)?|tarry|tar[- ]like)"#
    private static let none = #"(?<!\b(no|not|without|never|isn't|wasn't|no more|no longer|stopped) )"#

    private static let describing = #"and|or|but|very|really|colou?red|colou?r|looking|ish|sticky|tarry|tar|seedy|chalky?|pasty|hard|soft|firm|loose|runny|watery|muco?usy?|slimy|thick|big|huge|small|little|light|dark|bright|green(ish)?|brown(ish)?|yellow(ish)?|orange|tan|gr[ae]y|white|black|red|newborn|baby|first|smelly|stinky|whole|full"#
    private static let linking = describing + #"|was|is|were|are|has|been|had|looks?|looked|seems?|seemed|turn(s|ed|ing)?|came|comes|out|went|got|gets|getting|again|today|tonight|still|now|all|both|so|too|super|pretty|quite|a|an|bit|kind|sort|of|kinda|sorta|almost|nearly|mostly|totally|completely|extremely|more|like|off|this|that|morning|time|in|with|the|it|it's|some|lots|which|one|second|third|last|blowout|explosive"#
    private static let following = describing + #"|again|today|tonight|yesterday|this|since|for|now|with|like|as|after|at|in colou?r|stuff|all|still|instead|too|which|so|because|sometimes|almost"#
    /// "Small amount of blood in the stools"; "Only a few streaks or flecks are seen."
    private static let traces = "streak(s|y|ed)?|specks?|spots?|flecks?|bits?|stuff|threads?|strings?|stringy|in|on|the|her|his"

    private static let blood = none + #"(?<!\b(any|zero|sign of|signs of|visible) )\bblood(y|ied)?\b(?! (tests?|types?|work|draws?|sugar|samples?|pressure|oranges?)\b)"#
    private static let bloodInStool = blood + #"( [\w']+){0,5} "# + stool + "|" + stool + #"( [\w']+){0,6} "# + blood
    /// Where a red or bloody spot can be, other than in what she passed.
    private static let elsewhere = #"\b(rash\w*|bottom|bum|butt|tush\w*|skin|sore|raw|irritat\w*|cheeks|genitals?|vagina\w*|vulva|labia|penis|circumcis\w*|scrotum|cord|stump|belly|nose|mouth|gums?|spit\w*|vomit\w*|nipples?|cream|ointment)\b"#

    private static let girls = #"\b(vagina\w*|vulva|labia)\b"#

    /// "Gray had a big one", for a boy called Gray.
    private static func withoutNames(_ names: [String], in note: String) -> String {
        names.flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { matches("^(" + [pale, red, black].joined(separator: "|") + ")$", $0) }.reduce(note) { note, name in
            AskPatterns.replacing(#"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\b('s)?(?! (poop|poo|stool))"#, with: " ", in: note)
        }
    }

    private static func joined(_ count: ClosedRange<Int>, by words: String) -> String { #"([ ,:;(/-]+("# + words + #")\b){\#(count.lowerBound),\#(count.upperBound)}"# }
    private static func matches(_ pattern: String, _ text: String) -> Bool { AskPatterns.matches(pattern, in: text) }
}

// MARK: View

/// Under a note, while it is typed. Save stays as it is.
struct StoolLines: View {
    let note: String
    var diaper: DiaperKind?
    /// Whose entry it is. In a sheet for a new one it is the baby on Today.
    var baby: Baby?
    let date: Date

    @Environment(\.managedObjectContext) private var context

    var body: some View {
        ForEach(lines, id: \.self) { line in
            CallLine(text: line).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lines: [String] {
        // Nearly every note stops here, without asking the log whose it is.
        guard !StoolAdvice.lines(for: note, diaper: diaper, birthDate: nil, on: date).isEmpty else { return [] }
        let babies = (try? context.fetch(Baby.request())) ?? [], whose = baby ?? PersistenceController.shared.preferredBaby(from: babies)
        return StoolAdvice.lines(for: note, diaper: diaper, names: babies.compactMap(\.name), birthDate: whose?.birthDate, on: date)
    }
}
