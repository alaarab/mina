import Foundation

/// The Guide's lines on safe sleep (`Guidance.safeSleep`) that a question is about, word for
/// word above Ask's answer: "can she sleep in her swing" is not for a small model to settle.
///
/// Too many is fine: the cost is a true sentence nobody needed. Pure, so it's tested.
enum AskSleep {
    /// In the Guide's order. The AAP's page is for "babies up to 1 year of age"; without a birthday she may be a newborn.
    ///
    /// Beside whom to call for an emergency only what was asked: "will she choke if she sleeps on her back" sounds like one. To a
    /// parent who tells of one, where she slept is for later.
    static func lines(for question: String, birthDate: Date?, isEmergency: Bool = false, on date: Date = .now) -> [String] {
        guard !isEmergency || matches(asks, question) else { return [] }
        guard birthDate.flatMap({ ChildAge.months(birthDate: $0, on: date) }) ?? 0 < 12 else { return [] }
        let asked = AskWords.aboutHer(question)
        // What makes her hot can be a fever, and that isn't for a line about clothes to explain.
        let found = topics.filter { matches($0.asked, asked) && ($0.alsoNeeds.map { matches($0, asked) } ?? true) }.flatMap(\.lines)
            .filter { $0 != Guidance.notTooWarm || !matches(AskSafety.fever, asked) }
        if found.isEmpty, matches(everything, asked) || matches(sids, asked) { return Guidance.safeSleep }
        return matches(sids, asked) ? Guidance.safeSleep : Guidance.safeSleep.filter(found.contains)
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { topics.map(\.asked) + topics.compactMap(\.alsoNeeds) + [everything, sids, asks] }

    private static func matches(_ pattern: String, _ asked: String) -> Bool { AskPatterns.matches(pattern, in: asked) }

    // MARK: Words

    private struct Topic {
        let asked: String
        /// What else the question has to have in it: a swing is mostly for playing.
        var alsoNeeds: String?
        let lines: [String]
    }

    private static let sleeping = #"\b(sle(ep|eps|eping|pt|epers?)|asleep|nap(s|ped|ping)?|snooz\w*|doz(e|es|ed|ing)|bed ?time|overnight|(at|all|through the) night|crib|cot|bassinet|(to|for|in) bed)\b"#
    private static let mayShe = #"\b(can|could|may|should|when|ok|okay|safe|unsafe|dangerous|allowed|needs?|use|using)\b"#

    private static let topics: [Topic] = [
        Topic(asked: #"\bon (her|his|their|the) (tummy|stomach|belly|front|side|back)\b|\bface ?down\b|\b(tummy|stomach|belly|side|back)[- ]?sleep\w*|\bprone\b|\bposition"#, alsoNeeds: sleeping, lines: [Guidance.onHerBack]),
        // Not out of bed, nor her eyes.
        Topic(asked: #"(?<!\beyes )\broll(s|ed|ing)?\b(?! (off|out|her eyes|his eyes|back in (her|his) head)\b)|\b(turn|flip|move|put|roll)(ing)? (her|him) (back )?(over|onto (her|his) back)\b"#,
              alsoNeeds: sleeping + #"|\bwak(e|es|ing)\b|\bswaddl"#, lines: [Guidance.onHerBack, Guidance.stopSwaddling]),
        // "Even babies with gastroesophageal reflux disease (GERD) should sleep flat on their backs."
        Topic(asked: #"\bprop(s|ped|ping)?\b|\belevat\w*|\bupright\b|\bsitting up\b|\binclin\w*|\bwedge\b|\brais(e|ed|ing) (the|her|his|one) (\w+ )?(head|crib|mattress|end|side)\b"#, alsoNeeds: sleeping, lines: [Guidance.onHerBack, Guidance.bareCrib]),
        Topic(asked: #"(?<!\b(wearable|under a|under the|under her|under his|wash|wash the|wash her|wash his) )\b(blankets?|comforters?|quilts?|duvets?|pillows?|(crib )?bumpers?( pads?)?|lovey|loveys|lovies|stuffed (animals?|toys?|bears?)|stuff(ie|ies)|(a|the|her|his|that|any|favou?rite) stuffy(?! (nose|head|room|air|and|or)\b)|teddy( bear)?|mattress(es)?|(bed|fitted|top|loose) sheets?|positioners?|sheepskin)\b"#,
              alsoNeeds: sleeping + "|" + mayShe, lines: [Guidance.bareCrib, Guidance.notTooWarm]),
        Topic(asked: #"\b(what|which|anything|something|toys?)\b.{0,25}\bin (her|his|the|a) (crib|bassinet|cot)\b"#, lines: [Guidance.bareCrib]),
        Topic(asked: #"\b(co|bed)[- ]?(sleep\w*|shar\w*)\b|\bshar\w* (a|the|my|our|your) bed\b|\bfamily bed\b|\b(my|our|your|(the|a) big|adult|(mom|mum|dad|grandma|nana|parents?)('s|s')?) bed\b|\bin bed with\b|\bcontact nap\w*|\bonly (sleeps?|naps?|falls asleep)\b.{0,20}\b(hold(ing)?|held|on (me|us)|in (my|our) arms|carr(y|ied))\b|\b(sle(ep|eps|eping|pt)|asleep|nap(s|ped|ping)?|doz(e|es|ed|ing)( off)?) ([\w']+ )?(with|next to|beside|on|on top of) (me|us|(mom|mum|mommy|mummy|dad|daddy|grandma|someone|somebody)|my (husband|wife|partner|chest|lap|arms?|shoulder|belly)|(her|his) (mom|mum|dad|brother|sister|twin))\b|\b(i|we|(her|his) (mom|mum|dad)|my (husband|wife|partner|mom|mum|dad)) (\w+ )?(sleep|sleeps|slept|nap|naps|napped) with (her|him|the baby|my baby|our baby)\b|\b(sle(ep|eps|eping|pt)|asleep|nap(s|ped|ping)?) (\w+ )?in (my|our|(her|his) (mom|mum|dad)'s) arms\b"#,
              lines: [Guidance.herOwnBed, Guidance.neverOnASofa]),
        // The parent, not her: "she falls asleep nursing" is every baby.
        Topic(asked: #"\b(i|i'm|i'll|we|we'll|(her|his) (mom|mum|dad)|my (husband|wife|partner))( (am|was|will|would|just|keep|kept|might|may|could|can|almost|nearly|always|often|sometimes|accidentally|both|ever|even|do|did))* (fall|falls|falling|fell|doz(e|es|ed|ing)|nod(s|ded|ding)?|pass(ed|ing)?) (asleep|off|out)\b.{0,40}\b(her|him|baby|nurs\w*|feed\w*|breast\w*|bed|couch|sofa|chair)\b"#,
              lines: [Guidance.herOwnBed, Guidance.neverOnASofa]),
        Topic(asked: #"\b(her|his|a|their) (own|separate|different) (bed)?room\b|\broom[- ]?shar\w*|\b(in|out of|leave|share) (my|our|your) (bed)?room\b"#, lines: [Guidance.herOwnBed]),
        Topic(asked: #"\b(couch|sofa|settee|arm ?chair|recliner|rocking chair|glider|cushions?)\b"#, alsoNeeds: sleeping, lines: [Guidance.bareCrib, Guidance.neverOnASofa]),
        Topic(asked: #"\b(swings?|car ?seats?|in the car|strollers?|prams?|buggy|pushchair|carriers?|slings?|(baby|moby|boba|solly|in (a|the|her|his)) wrap)\b"#, alsoNeeds: sleeping, lines: [Guidance.outOfHerSeat]),
        // By name on the page or its list of what isn't made for sleep, or the same kind of thing.
        Topic(asked: #"\b(bouncers?|bouncy (seat|chair)|rockers?|rock ?(n|and|'n'?) ?play|mamaroo|loungers?|boppy|dock[- ]?a[- ]?tots?|(baby|sleep) (nests?|pods?)|hammocks?|high ?chair|play ?mat)\b"#, alsoNeeds: sleeping, lines: [Guidance.bareCrib, Guidance.outOfHerSeat]),
        Topic(asked: #"\bweighted\b|\bsleep ?sacks?\b|\bwearable blankets?\b|\boverheat\w*"#, lines: [Guidance.notTooWarm]),
        Topic(asked: #"\b(hats?|beanies?|socks|mittens|layers?|pajamas|pjs|wear|dress(ed)?|cold|how warm|warm enough|keep(ing)? (her|him) warm)\b"#, alsoNeeds: sleeping, lines: [Guidance.notTooWarm]),
        Topic(asked: #"\bswaddl\w*"#, lines: [Guidance.stopSwaddling]),
        Topic(asked: #"\b(smok(e|es|ed|ers?|ing)|vap(e|es|ed|ing)|cigarettes?)\b(?! (alarms?|detectors?|salmon|meat|ham|turkey|fish|cheese|from)\b)(?!.*\bfire)"#, lines: [Guidance.noSmoke]),
    ]

    private static let asks = #"^\W*((so|and|but|also|hi|hey) )?(will|would|can|could|should|may|is|are|do|does|what|how|when|where|why)\b"#
    /// Only when none of the above says which line is meant.
    private static let everything = #"\bsafe(ly|r|st)? (for (her|him|a baby|babies|newborns?) )?(to )?(sleep|nap)\w*|\bsle(ep|eping) (\w+ )?safe(ly|r)?\b|\bwhere (should|can|could|must|do) ([\w']+ ){1,3}(sleep|nap)\b|\bhow should ([\w']+ ){1,3}sleep\b"#
    private static let sids = #"\bsids\b|\bsudden (unexpected |unexplained )?infant\b|\b(crib|cot) death\b"#
}
