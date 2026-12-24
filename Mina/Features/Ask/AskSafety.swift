import Foundation

/// Fever, breathing, a baby who won't wake: questions whose answer can't depend
/// on how a small model words it tonight, or on whether it answers at all. The
/// guide already says when to get help, so its own lines for what was asked are
/// shown above the reply, word for word. Pure, so it's tested.
enum AskSafety {
    /// What a parent might ask, and the words its lines in the guide use. Too
    /// many matches is fine: the cost is a true sentence nobody needed.
    private static let topics: [(asked: String, guide: String)] = [
        (#"\bfever|\btemps?\b|\btemperature|thermometer|degrees|burning up|\b(feels?|is|seems?|so|very|really) (hot|warm)\b"#, "temperature|fever"),
        (#"\bbreath|wheez|grunt|\bgasp|\bchok|nostril|\bribs\b"#, "breathing"),
        (#"\b(lips?|face|skin|mouth|tongue)\b.{0,20}\b(blue|bluish|gr[ae]y|purple)\b|\b(blue|bluish|gr[ae]y|purple)\b.{0,12}\b(lips?|face|skin|mouth|tongue)\b|\b(turn\w*|looks?|looking|going|is|she's)( \w+){0,2} (blue|bluish|gr[ae]y|purple)\b"#, "blue"),
        (#"\b(won't|wont|can't|cant|cannot|not|hard to|trouble|difficult to) (wake|waking|rouse|eat|feed|nurse|take(?! (a |any |her )?(few |first )?(steps?|turns|spoon|cup)\b))|\b(limp|floppy|unresponsive|lethargic|listless)\b|\brefus|(\b(not|stopped|stops|no longer)|n't) (\w+ )?(moving\b(?! (her|his|on|to|up)\b)|respond(s|ing)?\b(?! to (her|his) name))"#, "wake|rouse"),
        (#"vomit|\b(throw(ing|s|n)?|threw) up\b|\bpuk|projectile|\bblood"#, "vomiting|blood"),
        (#"dehydrat|\bdry (mouth|diaper)|\bdark (urine|pee)|\b(no|few|fewer|enough|less|not|hasn't|isn't)\b.{0,25}\b(wet|pee|peed|peeing)\b"#, "wet diapers|dehydration"),
        (#"jaundice|\byellow\w*\b.{0,10}\b(skin|eyes?|face)\b|\b(skin|eyes?|face|she|she's)\b.{0,15}\byellow"#, "yellow"),
        (#"\b(white|red|black|bloody)\b.{0,15}\b(poop|poo|stools?|diaper)\b|\b(poop|poo|stools?|diaper)\b.{0,20}\b(white|red|black)\b"#, "stool"),
        (#"inconsolable|scream|\b(won't|wont|can't|cant|doesn't|not) (stop|settle|calm|be settled|be soothed)|\bcr(y|ying)\b.{0,25}\b(hours?|different|weird|strange|odd)\b"#, "crying"),
    ]

    /// The guide's "when to get help" lines that bear on the question, in its order.
    static func help(for question: String, stage: GuideStage?) -> [String] {
        // Dictation and the keyboard both type a curly apostrophe.
        let asked = question.replacingOccurrences(of: "\u{2019}", with: "'")
        let matched = topics.filter { matches($0.asked, in: asked) }
        return lines(for: stage).filter { line in matched.contains { matches($0.guide, in: line) } }
    }

    // MARK: Without the model

    /// Ask's whole answer when the model has no part in it, in the order it's shown.
    struct GuideReply {
        /// The guide's lines about what was asked.
        let help: [String]
        /// What the lists say, and `Development.ifNotYet`.
        var notYet: [String] = []
        let text: String
        /// Its whole list, when nothing in it was matched: the words are only
        /// a way in, and missing them must not read as good news.
        let list: [String]
        var ideas: [String] = []
        var notes: [Development.Note] = []
    }

    static let ifWorried = "If you're worried, call her pediatrician, or emergency services if it can't wait."

    /// Things to tap that show what this is for. Each one finds lines at any age.
    static let starters = ["She has a fever", "She's breathing fast", "She's hard to wake", "She keeps throwing up"]

    static func guideReply(for question: String, stage: GuideStage?, development: AskDevelopment.Found? = nil) -> GuideReply {
        let help = help(for: question, stage: stage)
        let notYet = development?.notYetLines ?? [], ideas = development?.ideas ?? [], notes = development?.notes ?? []
        if !help.isEmpty {
            return GuideReply(help: help, notYet: notYet, text: "That's what the Guide says, going by the words you used. It can't tell what is wrong. \(ifWorried)", list: [], ideas: ideas, notes: notes)
        }
        if let development, !development.unwell {
            let text = development.notYet
                ? "Those are the Guide's own words, going by the ones you used. Ask can't tell how she is developing, so it leaves that to her clinician."
                : "This is what the Guide says about that, going by the words you used."
            return GuideReply(help: [], notYet: notYet, text: text, list: [], ideas: ideas, notes: notes)
        }
        guard development == nil else {
            return GuideReply(help: [], notYet: notYet, text: "She may be hurt or ill too, and Ask can't tell. \(ifWorried) This is the Guide's whole list of when to get help:", list: lines(for: stage))
        }
        return GuideReply(help: [], text: """
        Nothing on the Guide's list matched those words. That doesn't mean nothing is wrong. \(ifWorried)

        Answers from her log need Apple Intelligence. This is the whole list:
        """, list: lines(for: stage))
    }

    private static func lines(for stage: GuideStage?) -> [String] {
        stage?.startMonth == nil ? Guidance.callTheDoctor : Guidance.olderCallTheDoctor
    }

    /// Every pattern above, to have them ready before the first question.
    static var patterns: [String] { topics.flatMap { [$0.asked, $0.guide] } }

    private static func matches(_ pattern: String, in text: String) -> Bool { AskPatterns.matches(pattern, in: text) }
}
