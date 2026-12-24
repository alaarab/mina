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
        (#"\b(won't|wont|can't|cant|cannot|not|hard to|trouble|difficult to) (wake|waking|rouse|eat|feed|nurse|take)|\b(limp|floppy|unresponsive|lethargic|listless)\b|\brefus"#, "wake|rouse"),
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
        let lines = stage?.startMonth == nil ? Guidance.callTheDoctor : Guidance.olderCallTheDoctor
        return lines.filter { line in matched.contains { matches($0.guide, in: line) } }
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
