import Foundation

/// Fever, breathing, a baby who won't wake: questions whose answer can't depend
/// on how a small model words it tonight, or on whether it answers at all. The
/// guide already says when to get help, so its own lines for what was asked are
/// shown above the reply, word for word. Pure, so it's tested.
enum AskSafety {
    /// What a parent might ask, and the words its lines in the guide use. Too
    /// many matches is fine: the cost is a true sentence nobody needed.
    private static let topics: [(asked: String, guide: String)] = [
        (fever + #"|\btemps?\b|\btemperature|(?<!\bbatter(y|ies) (in|of|for) (the|her|his|my|our) )thermometer(?! batter)|degrees|\b(is|seems?|so|very|really) (hot|warm)\b"#, "temperature|fever"),
        (#"\bbreath(?!able)|wheez|grunt|\bgasp|\bchok|nostril|\bribs\b|\bpanting\b|\bnose\b.{0,10}\bflar|\bchest\b.{0,15}\b(suck|pull|cav)\w* in\b"#, "breathing"),
        (AskEmergencies.blueOrGray.joined(separator: "|"), "blue"),
        (#"\b(won't|wont|can't|cant|cannot|not|hard to|trouble|difficult to) (wake|waking|rouse|eat"# + unlessPicky + #"|feed|nurse|take(?! (a |any |her )?(few |first )?(steps?|turns|spoon|cup)\b)(?<!\b(i|we) (just |really |honestly |simply )?(can't|cannot|not) take))|\b(limp|floppy|unresponsive|lethargic|listless)\b|\brefus|(\b(not|stopped|stops|no longer)|n't) (\w+ )?(moving\b(?! (her|his|on|to|up)\b)|respond(s|ing)?\b(?! to (her|his) name))|\b(isn't|isnt|doesn't|doesnt|didn't|didnt|hasn't|hasnt) (\w+ )?(wake|waking|woken)\b(?! (up )?(at|in|during) )|\btoo (sleepy|tired) to\b|\b(very|really|extra|unusually) sleepy\b"#, "won't wake|rouse"),
        (notEating, "refuses|dehydration"),
        (#"vomit|\b(throw(ing|s|n)?|threw) up\b|\bpuk|projectile|\bblood(?! (tests?|type|sugar|work|draw|sample|pressure|oranges?)\b)|\bspit\w*\b.{0,15}\bgreen\b|\bgreen\b.{0,5}\bspit|\bkeep(ing)? (\w+ ){0,2}down\b"#, "vomiting|blood"),
        (#"dehydrat|\bdiarrh|\bdry (mouth|diaper)|\b(mouth|diapers?)\b.{0,15}\bdry\b|\bdark (urine|pee)|\b(urine|pee)\b.{0,12}\bdark\b|\b(one|two|three|four|five|[1-5]) wet\b|\b(no|few|fewer|enough|less|not|only|just|hasn't|hasnt|isn't|isnt|doesn't|doesnt|didn't|didnt)\b.{0,25}\b(wet|pee|peed|peeing)\b"#, "wet diapers|dehydration"),
        (#"\bsunken\b"#, "sunken"),
        // Only the older list has these: a newborn cries without them.
        (#"\b(no|without|fewer|any) (\w+ )?tears\b"#, "tears"),
        // So are these.
        (#"\bstiff neck\b|\bneck\b.{0,15}\bstiff\b|\b(can't|cannot|won't|not|unable to) (\w+ to )?(move|bend|turn) (her|his) neck\b"#, "stiff neck"),
        (#"\b(cr(y|ies|ied|ying)|shriek\w*|hurts?|hurting)( (her|him))? (when|whenever|if|every time|each time|as soon as) (i|we|you|someone|somebody|anyone|anybody) (touch\w*|mov(e|es|ed)|lift\w*|pick\w*( up)?|hold\w*|held) (her|him|the baby)\b(?! (bottle|cup|toys?|blanket)\b|( \w+){0,2} (to|into|onto|from) (the|her|his|my|our|a|daycare)\b)|\b(cr(y|ies|ied|ying)|shriek\w*|hurts?|hurting)( (her|him))? (when|whenever|if|every time) ((she|he|she's|he's|she is|he is|being) )?(is )?(touched|moved|lifted|picked up|held)\b"#, "touched or moved"),
        (#"jaundice|\bbilirubin\b|\byellow\w*\b.{0,10}\b(skin|eyes?|face|belly|tummy|stomach|chest|arms?|legs?|hands?|feet|whites)\b|\b(skin|eyes?|face|belly|tummy|stomach|chest|arms?|legs?|hands?|feet|she|she's|he|he's)\b(?! (poop|pee|spit|spat|threw|throw|vomit|puk|sneez|cough|wear|wore|love|like|want|play)\w*).{0,15}\byellow\w*(?! (\w+ )?(poops?|poo|stools?|diapers?|pee|snot|mucus|boogers?|goop|gunk|crust\w*|discharge|pus|stuff|spit|duck|toy|ball|block|cup|blanket|dress|shirt|hat|onesie)\b)"#, "yellow"),
        (#"\b(white|gr[ae]y|pale|chalk\w*|clay)\b.{0,15}\b(poop|poo|stools?)\b|\b(poop|poo|stools?|diaper)\b.{0,20}\b(white|gr[ae]y|pale|chalk\w*|clay)\b"#, "meconium|light gray"),
        (#"\b(red|black|bloody)\b.{0,15}\b(poop|poo|stools?|diaper)\b|\b(poop|poo|stools?|diaper)\b.{0,20}\b(red|black|tar|tarry)\b"#, "stool"),
        (#"inconsolable|scream|\b(won't|wont|can't|cant|doesn't|not) (stop|settle|calm|be settled|be soothed)|\bcr(y|ying|ies|ied)\b.{0,25}\b(hours?|different|weird|strange|odd|non-?stop)\b|\bget (her|him) to (stop crying|settle|calm)|\bnothing\b.{0,10}\b(calms?|settles?|soothes?)\b|\bhigh[- ]pitched\b"#, "crying"),
    ]

    static let fever = #"\bfever|\bburning (up|hot)\b|\bfeels? (\w+ )?(hot|warm)\b|\bchills\b|\b(3[89]|4[01])([.,]\d+|(?= ?(°|c\b)))(?!\d| ?(cm|in\b|inch|lb|pound|kg|kilo|oz|ounce|ml|%|week))|\b10[0-6]([.,]\d+|(?= ?(°|f\b)))(?!\d| ?(cm|in\b|inch|lb|pound|kg|kilo|oz|ounce|ml|%))"#
    /// "She won't eat vegetables", and that's all of it.
    private static let unlessPicky = #"(?! (any |her |his |the |green )?(vegetables?|veggies|greens|fruits?|meat|vegetables? (and|or) fruits?|fruits? (and|or) vegetables?)\W*$)"#
    static let notEating = #"\b(not|isn't|isnt|hasn't|hasnt|doesn't|doesnt|didn't|didnt|won't|wont|no longer|stopped|stops|barely|hardly) (\w+ ){0,2}(eat|eats|eating|eaten|ate|nursed|drink|drinking|drank|latch|latching)\b"# + unlessPicky + #"|\b(has not|hasn't|hasnt) (been )?fed\b|\b(skipp|miss)(ed|ing) (\w+ ){0,3}(feed(ing)?s?|bottles?)\b|\b(not|no|doesn't|doesnt) (\w+ )?(want|interest|interested)\b.{0,12}\b(eat|eating|feed|nurse|milk|bottle|breast)\b|\bwithout (a |any )?(feed|feeding|eating|bottle|milk)\b"#

    /// The guide's "when to get help" lines that bear on the question, in its order.
    static func help(for question: String, stage: GuideStage?, in region: HelpRegion) -> [String] {
        let asked = AskToddler.withoutTheOrdinary(AskWords.aboutHer(question), stage: stage)
        let matched = topics.filter { matches($0.asked, in: asked) }
        let lines = firstTwoWeeks(question, asked, stage).map(region.text) + region.whenToGetHelp(stage).filter { line in matched.contains { matches($0.guide, in: line) } }
        guard stage?.isUnderThreeMonths ?? true, isFeverUnderHerArm(asked) else { return lines }
        // Beside it, the rectal 100.4 would say that 99.5 is no fever.
        return [Guidance.armpitFeverUnderThreeMonths] + lines.filter { $0 != Guidance.feverUnderThreeMonths || matches(rectal, in: asked) }
    }

    /// On day 3, "only 2 wet diapers" had only the line that counts "after day 5", which reads as if two were enough. What
    /// the Guide says of these days is on her stage and not under "When to get help": its words, and `Worth a call` for its heading.
    private static func firstTwoWeeks(_ question: String, _ asked: String, _ stage: GuideStage?) -> [String] {
        guard let stage, stage.ageDays.upperBound < 14 else { return [] }
        var lines: [String] = []
        // The later stage's count is in "When to get help" already.
        if matches(fewWet, in: asked) { lines += stage.watchFor.filter { $0.contains("wet diapers than her age") || $0.contains("wet diapers on day 4") }.map(worthACall) }
        if matches(noStool, in: asked) { lines += stage.watchFor.filter { $0.hasPrefix("No stool") }.map(worthACall) }
        if matches(spotOfBlood, in: asked) { lines += stage.diapers.filter { $0 == Guidance.spotOfBlood } }
        // "Her weight dropped" is taken out of `asked`, where it can't be a fall.
        if matches(lostWeight, in: AskWords.read(question)) { lines += stage.growth + stage.watchFor.filter { $0.contains("birth weight") }.map(worthACall) }
        if matches(longWithoutFeed, in: asked) { lines += stage.feeding.filter { matches(#"\b(wake|waking) her\b"#, in: $0) } }
        return lines
    }

    static func worthACall(_ line: String) -> String { "Worth a call: " + line.prefix(1).lowercased() + line.dropFirst() }
    private static let fewWet = #"\b(wet|pee|peed|peeing|urine)\b|\bdry diaper"#
    private static let noStool = #"\b(no|without|hasn't|hasnt|haven't|not|didn't|didnt|doesn't|doesnt|stopped|isn't|isnt)\b.{0,20}\b(poop\w*|poo|stools?|dirty|bowel movements?)\b|\bconstipat\w*"#
    private static let spotOfBlood = #"\bblood\w*\b.{0,30}\b(diapers?|napp(y|ies)|vagina\w*|vulva|labia)\b|\b(diapers?|napp(y|ies)|vagina\w*|vulva|labia)\b.{0,30}\bblood|\bspots? of blood\b"#
    private static let lostWeight = #"\b(lost|losing|lose|loses|loss|drop\w*|fell|down|under|below|not gain\w*|(isn't|hasn't|isnt|hasnt) (\w+ )?gain\w*)\b.{0,30}(\b(weight|percent|ounces|oz|pounds|lbs?|grams)\b|%)|\bweight\b.{0,20}\b(loss|lost|down|dropp\w*|fell|low|falling)\b|\bbirth ?weight\b"#
    private static let longWithoutFeed = #"\b(wak(e|ing) (her|him)( up)?|let (her|him) sleep)\b.{0,25}\b(feed|feeds|feeding|eat|nurse|bottle)\b|\bhow long\b.{0,30}\b(without|between)\b.{0,12}\b(eat\w*|feed\w*|food|milk|bottles?)\b|\b(once|one|1|two|2) (feeds?|feedings?|bottles?) in\b|\b(hasn't|hasnt|has not|not|didn't|didnt) (\w+ )?(eaten|ate|eat|fed|nursed) (in|for|since)\b"#

    /// By the limits of the sheet where a reading is typed. Without a birthday it takes her to be under three months.
    private static func isFeverUnderHerArm(_ asked: String) -> Bool {
        let fevers = [Guidance.armpitFeverUnderThreeMonths, Guidance.feverUnderThreeMonths]
        return matches(underArm, in: asked) && AskPatterns.ranges(reading, in: asked)
            .compactMap { Double(asked[$0].replacingOccurrences(of: ",", with: ".")) }
            .compactMap { TemperatureAdvice.text(typed: $0, birthDate: nil, on: .now) }.contains(where: fevers.contains)
    }

    private static let underArm = #"\b(arm ?pits?|under ?arms?|under (her|his|the|an) (\w+ )?arm|axilla\w*)\b"#
    /// Not her age, a weight or a time.
    private static let reading = #"(?<![\d.,:/])\d{2,3}([.,]\d+)?(?![.,]?\d|[:/]| ?(%|percent|days?|weeks?|wks?|months?|min\w*|hours?|hrs?|oz|ounces?|ml|cm|inch\w*|lbs?|pounds?|kg|grams?|[ap]m\b|times?|th\b))"#
    private static let rectal = #"\brectal"#

    /// What is shown above the model's answer, under the emergencies the question
    /// is about. Where the Guide has neither, say for a rash or a pea up her nose,
    /// or Ask doesn't know what the question is about, the answer would stand there by
    /// itself. Of "Other reasons to call 911" only the
    /// line that matched is shown, and she may need help without being that ill.
    static func aboveTheAnswer(to question: String, stage: GuideStage?, emergencies: [Emergencies.Topic], in region: HelpRegion) -> [String] {
        let help = help(for: question, stage: stage, in: region)
        if help.isEmpty, !emergencies.isEmpty, emergencies.allSatisfy({ $0.id == "other" }) { return [region.text(Emergencies.ifInDanger)] }
        return help.isEmpty && emergencies.isEmpty && mayNeedHelp(question) ? [ifWorried] : help
    }

    /// Something in it may mean that she is ill, whatever else is asked.
    static func hasSigns(_ question: String, stage: GuideStage?, in region: HelpRegion) -> Bool {
        let asked = AskWords.aboutHer(question)
        return !help(for: question, stage: stage, in: region).isEmpty || AskDevelopment.mayBeUnwell(asked) || matches(seemsWrong, in: asked)
    }

    /// Everything but what is plainly ordinary. No list of signs is ever whole: of 236
    /// phrases written by somebody who hadn't seen the ones here, 66 matched nothing.
    private static func mayNeedHelp(_ question: String) -> Bool {
        let asked = AskWords.aboutHer(question)
        return AskDevelopment.mayBeUnwell(asked) || matches(seemsWrong, in: asked) || !AskOrdinary.isOrdinary(question)
    }

    private static let seemsWrong = unlikeHerself + #"|\bcough\w*"#
    private static let unlikeHerself = #"\bsoft spot\b|\bfontanel|\bsunken\b|\bpale\b|\bnot (herself|himself)\b|\bsomething('s| is) (really |very )?(wrong|off)\b|\beyes\b.{0,20}\broll\w*\b.{0,6}\bback\b|\bhaving (a )?fits?\b|\b(bleach|ammonia|detergent|cleaner|chemicals?)\b.{0,30}\b(eyes?|skin)\b|\bunder ?water\b|\b(banged|smashed|whacked) (her|his)\b|\bstuck (up|in) (her|his) (nose|ears?)\b|\bacting (really |very )?(weird|strange|odd|funny|off|differently)\b|\bout of it\b|\b(very|so|really|too|seems|looks|is) weak\b"#

    // MARK: Without the model

    /// Ask's whole answer when the model has no part in it, in the order it's shown.
    struct GuideReply {
        /// Whom to call for what may have happened.
        let emergencies: [Emergencies.Topic]
        /// The guide's lines about what was asked, or `ifWorried` above what isn't about that.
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

    /// Under a card that says to call now, "if it can't wait" would take it back.
    static func whoToCall(_ emergencies: [Emergencies.Topic], in region: HelpRegion) -> String { emergencies.isEmpty ? ifWorried : region.text(Emergencies.ifInDanger) }

    /// Things to tap that show what this is for. Each one finds lines at any age.
    static let starters = ["She has a fever", "She's breathing fast", "She's hard to wake", "She keeps throwing up"]

    static func guideReply(for question: String, stage: GuideStage?, ageDays: Int? = nil, development: AskDevelopment.Found? = nil, foods: [String] = [], sleep: [String] = [], milk: [String] = [], answers: [AskQuestions.Answer] = [], in region: HelpRegion) -> GuideReply {
        let emergencies = AskEmergencies.topics(for: question, ageDays: ageDays ?? stage?.ageDays.lowerBound, in: region)
        let help = help(for: question, stage: stage, in: region), whoToCall = whoToCall(emergencies, in: region)
        let lines = region.whenToGetHelp(stage), notYet = development?.notYetLines ?? [], ideas = development?.ideas ?? [], notes = development?.notes ?? []
        if !help.isEmpty {
            return GuideReply(emergencies: emergencies, help: help, notYet: notYet, text: "That's what the Guide says, going by the words you used. It can't tell what is wrong. \(whoToCall)", list: [], ideas: ideas, notes: notes)
        }
        if let development, !development.unwell {
            // About her parent: the note itself says whom to call.
            if notes.contains(where: { $0.id == "parents" }) {
                return GuideReply(emergencies: emergencies, help: [], notYet: notYet, text: "This is what the Guide says about that, going by the words you used.", list: [], ideas: ideas, notes: notes)
            }
            // "She won't look at me" can be a milestone and can be tonight. Ask can't tell which, so whom to call comes first.
            let comesFirst = development.notYet || mayNeedHelp(question)
            let text = development.notYet
                ? "Those are the Guide's own words, going by the ones you used. Ask can't tell how she is developing. Her clinician can."
                : "This is what the Guide says about that, going by the words you used."
            return GuideReply(emergencies: emergencies, help: comesFirst ? [ifWorried] : [], notYet: notYet, text: comesFirst ? text : text + " " + ifWorried, list: [], ideas: ideas, notes: notes)
        }
        guard development == nil else {
            return GuideReply(emergencies: emergencies, help: emergencies.isEmpty ? [ifWorried] : [], notYet: notYet,
                              text: "She may be hurt or ill too, and Ask can't tell. \(emergencies.isEmpty ? "" : whoToCall + " ")This is the Guide's whole list of when to get help:", list: lines)
        }
        guard emergencies.isEmpty else {
            return GuideReply(emergencies: emergencies, help: [], text: "That's what the Guide says, going by the words you used. It can't tell what is wrong. \(whoToCall)", list: [])
        }
        // "She has a cough and is so weak": what helps a cough isn't all there is to say to that.
        let asked = AskWords.aboutHer(question)
        if !answers.isEmpty, AskDevelopment.mayBeUnwell(asked) || matches(unlikeHerself, in: asked) {
            return GuideReply(emergencies: [], help: [], text: "This is what the Guide says about that, going by the words you used. She may be ill too, and Ask can't tell. \(ifWorried) This is the Guide's whole list of when to get help:", list: lines)
        }
        guard foods.isEmpty, sleep.isEmpty, milk.isEmpty, answers.isEmpty else {
            return GuideReply(emergencies: [], help: [], text: "This is what the Guide says about that, going by the words you used. \(ifWorried)", list: [])
        }
        return GuideReply(emergencies: [], help: [], text: """
        Nothing on the Guide's list matched those words. That doesn't mean nothing is wrong. \(ifWorried)

        Answers from her log need Apple Intelligence. This is the whole list:
        """, list: lines)
    }

    /// Every pattern above, to have them ready before the first question.
    static var patterns: [String] { topics.flatMap { [$0.asked, $0.guide] } + [seemsWrong, unlikeHerself, underArm, reading, rectal, fewWet, noStool, spotOfBlood, lostWeight, longWithoutFeed] }

    private static func matches(_ pattern: String, in text: String) -> Bool { AskPatterns.matches(pattern, in: text) }
}
