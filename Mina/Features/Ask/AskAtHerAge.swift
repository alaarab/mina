import Foundation

/// What the Guide already says for her age on what was asked: how often she eats, naps, baths, the cord.
///
/// The model has these notes and answers from them. Without it Ask said "Nothing on the Guide's list matched" to "how often
/// should she poop", with the answer one tab away. Nothing here is a copy, so what the Guide says is what Ask says. Pure, so it's tested.
enum AskAtHerAge {
    static let title = "For her age"

    /// At most four lines, what to call about first. Nothing beside whom to call for an emergency, and nothing for a question about the log.
    static func lines(for question: String, stage: GuideStage?, isEmergency: Bool = false, in region: HelpRegion) -> [String] {
        let asked = AskWords.read(question)
        guard let stage, !isEmergency, !matches(AskQuestions.forTheLog, asked) else { return [] }
        var lines: [String] = []
        for topic in topics where stage.ageDays.lowerBound < topic.untilDays && matches(topic.asked, asked) {
            let stages = [stage] + (topic.isTheSameAtAnyAge ? Guidance.stages : [])
            lines += stages.flatMap { said(at: $0, topic, region) }.filter { matches(topic.says, $0) }
        }
        var seen: Set<String> = []
        lines = lines.filter { seen.insert($0).inserted }
        let toCallAbout = lines.filter(isToCallAbout)
        return Array((toCallAbout + lines.filter { !isToCallAbout($0) }).prefix(4))
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { topics.flatMap { [$0.asked, $0.says] } }

    private static func matches(_ pattern: String, _ text: String) -> Bool { AskPatterns.matches(pattern, in: text) }

    private static func isToCallAbout(_ line: String) -> Bool { line.hasPrefix("Worth a call") || line.contains("call her pediatrician") }

    private static func said(at stage: GuideStage, _ topic: Topic, _ region: HelpRegion) -> [String] {
        topic.lists.flatMap { part -> [String] in
            switch part {
            case .feeding: return stage.feeding
            case .diapers: return stage.diapers
            case .sleep: return stage.sleep
            case .growth: return stage.growth
            case .checkups: return stage.checkups
            case .watchFor: return stage.watchFor.map(AskSafety.worthACall)
            case .everyday: return stage.startMonth == nil ? Guidance.everyday : Guidance.olderEveryday
            case .solids: return Guidance.solids
            case .safeSleep: return Guidance.safeSleep
            case .whenToCall: return region.whenToGetHelp(stage)
            }
        }
    }

    // MARK: Words

    private enum Part { case feeding, diapers, sleep, growth, checkups, watchFor, everyday, solids, safeSleep, whenToCall }

    private struct Topic {
        let asked: String
        let lists: [Part]
        /// What a line has to have in it.
        let says: String
        /// Only for a child younger than this.
        var untilDays = Int.max
        /// The other stages' lines say it as well.
        var isTheSameAtAnyAge = false
    }

    private static let topics: [Topic] = [
        Topic(asked: #"^(?!.*\b(freezer|fridge|stash|water)\b).*(\bhow (much|many (oz|ounces|ml)|big)\b.{0,30}\b(milk|formula|eat|drink|feeds?|feeding|nurse|bottles?)\b|\benough (milk|formula|food|to eat|breast ?milk)\b|\b(eat|eating|drink|drinking|nurs\w+) enough\b|\bgetting enough\W*$|\bhow (often|many times)\b.{0,25}\b(eat|feed|nurse|fed|bottle)\w*)"#,
              lists: [.feeding], says: #"^(?!Vitamin).*\boz\b|\bfeeds a day\b|\btimes in 24 hours\b|\bmeals\b"#),
        Topic(asked: #"\benough (milk|formula|to eat|breast ?milk)\b|\b(eat|eating|drink|drinking|nurs\w+) enough\b|\bgetting enough\W*$|\bhow many\b.{0,15}\b(wet|diapers?)\b"#, lists: [.diapers], says: #"\bwet\b"#),
        Topic(asked: #"\bcluster\b|\bgrowth spurt|\balways hungry\b|\b(nurs|eat|feed|hungry)\w*\b.{0,25}\b(every (half |half an |single )?hour|all the time|constantly|non-?stop|again already|all evening|so (often|much))\b"#,
              lists: [.feeding, .growth, .everyday], says: #"cluster feeding|growth spurt"#, untilDays: 183),
        Topic(asked: #"^(?!.*\b(green|blood\w*|red|projectile|forceful\w*)\b).*(\bspit(s|ting)?( \w+)?[- ]?ups?\b|\breflux\b)"#, lists: [.everyday, .watchFor], says: #"spit-up"#, untilDays: 183),
        Topic(asked: #"\bburp|\bhiccup"#, lists: [.everyday], says: #"^Burp"#, untilDays: 183),
        Topic(asked: #"\bvitamins?\b"#, lists: [.feeding], says: #"\bVitamin D\b"#),
        Topic(asked: #"\biron\b(?!ing)"#, lists: [.feeding, .checkups, .solids], says: #"\biron\b"#, untilDays: 548),
        Topic(asked: #"\bsolids?\b(?! (sleep|stretch|night|hours?|\d))|\bbaby[- ]led\b|\bblw\b|\bpur[eé]es?\b|\b(start|begin|introduc\w*|ready for|first) (\w+ ){0,2}(foods?|cereal)\b"#,
              lists: [.solids], says: #"^(Start at|One new food|Soft or pureed|From the start)"#, untilDays: 365),
        Topic(asked: #"\b(stop|stopping|wean\w*|quit|give up|get rid of|done with|too old for|off)\b.{0,15}\bbottles?\b"#, lists: [.feeding], says: #"done with bottles"#, isTheSameAtAnyAge: true),
        Topic(asked: #"\bmilk (come|comes|came|coming) in\b|\bcolostrum\b"#, lists: [.feeding], says: #"\bcomes in\b"#, untilDays: 14),
        Topic(asked: #"\b(should|do|must) (i|we) wake (her|him)\b|\bwak(e|ing) (her|him) (up )?(to|for)\b"#, lists: [.feeding], says: #"\bwak(e|ing) her\b|longer stretch at night"#, untilDays: 28),
        Topic(asked: #"\bhow (often|many)\b.{0,25}\b(poop\w*|poo|stools?|dirty)\b|\b(poop\w*|stools?|poo)\b.{0,20}\b(colou?r|normal|green|brown|orange|yellow|seedy|mustard|look like|watery|loose|every feed|a lot|so (often|much))\b|\b(colou?r|green|orange|yellow|seedy|watery|loose|normal)\b.{0,15}\b(poop|stools?|poo)\b|\bmeconium\b"#,
              lists: [.diapers], says: #"\bstools?\b|\bdirty\b|\bmeconium\b"#),
        Topic(asked: #"\bcolou?rs?\b.{0,20}\b(poop|poo|stools?|diaper)\b|\b(poop|poo|stools?|diaper) colou?rs?\b"#, lists: [.whenToCall], says: #"^White(,| or) light gray"#),
        // The Guide's line on spots of the skin that go by themselves. A rash may be something else.
        Topic(asked: #"^(?!.*\brash).*(\b(bumps?|pimples?|acne|white (dots|spots))\b.{0,20}\b(face|nose|cheeks?|chin|forehead)\b|\b(face|nose|cheeks?|chin|forehead)\b.{0,20}\b(bumps?|pimples?|acne|white (dots|spots))\b|\bbaby acne\b|\bmilia\b|\bskin\b.{0,12}\bpeel|\bpeel\w*\b.{0,12}\bskin\b)"#,
              lists: [.everyday], says: #"baby acne"#, untilDays: 56),
        Topic(asked: #"\bcord\b|\bbelly ?button\b|\bumbilical\b|\bstump\b"#, lists: [.everyday, .checkups, .watchFor], says: #"\bcord stump\b"#, untilDays: 56, isTheSameAtAnyAge: true),
        Topic(asked: #"\bhow (often|many)\b.{0,20}\b(bath\w*|wash)\b|\b(first|sponge) baths?\b|\bbath(e|ing)? (her|him|a newborn|my newborn|every)\b|\bbaths?\b.{0,20}\b(a week|every|daily|often)\b"#, lists: [.everyday], says: #"^Sponge baths"#, untilDays: 183),
        Topic(asked: #"\bsleep\w*\b.{0,20}\b(through|all night|longer|stretch\w*|worse|regress\w*|badly)\b|\b(wak(e|es|ing)|up)\b.{0,25}\b(at night|(every|all) night|every (\w+ )?hours?|so (often|much)|all the time)\b|\bnight ?wak\w*"#,
              lists: [.sleep], says: #"^(?!Day/night).*(\bstretch|\bnights?\b|\bphases\b|\bwaking\b)"#),
        Topic(asked: #"\bhow (much|many|long)\b.{0,30}\b(sleep|naps?|awake)\b|\bwake windows?\b|\b(nap|sleep) schedule\b|\b(enough|too much) sleep\b|\bsleep(s|ing)? (enough|too much|so much)\b|\bover ?tired\b"#,
              lists: [.sleep], says: #"\bhours\b|\bnaps\b|\bawake\b|\bwake windows\b"#),
        Topic(asked: #"\b(days? and nights?|nights? and days?)\b|\bday[/-]night\b"#, lists: [.sleep], says: #"\bday and night\b|\bday/night\b"#, untilDays: 91, isTheSameAtAnyAge: true),
        Topic(asked: #"\bonly (sleeps?|naps?|falls asleep|settles?)\b.{0,25}\b(held|hold|arms|on me|carried)\b|\bspoil\w*\b.{0,15}\b(her|him|baby|newborn)\b|\b(hold|holding|carry|carrying|pick(ing)?)\b.{0,15}\btoo (much|often)\b|\bwants? to be (held|carried)\b"#,
              lists: [.everyday], says: #"can't spoil"#, untilDays: 91),
        Topic(asked: #"\bbrush\w*\b.{0,20}\b(teeth|tooth|gums)\b|\b(teeth|tooth)\b.{0,20}\bbrush|\btooth ?(paste|brush)\b|\bfluoride\b|\bdentists?\b|\bcavit(y|ies)\b"#,
              lists: [.everyday, .checkups], says: #"^Brush her teeth|^First dentist"#, isTheSameAtAnyAge: true),
        Topic(asked: #"\b(which|what|when|how long|outgr\w*|turn|switch|safe\w*|install\w*)\b.{0,25}\bcar ?seats?\b|\b(rear|forward|front|backward)[- ]?facing\b|\bfac(e|es|ing) (forwards?|front|the front|backwards?)\b"#, lists: [.everyday], says: #"^In the car, she rides"#, isTheSameAtAnyAge: true),
        Topic(asked: #"\bhow many layers\b|\bhow (should|do) (i|we) dress (her|him)\b|\bwhat should (she|he) wear\b"#, lists: [.safeSleep], says: #"^One layer more"#, untilDays: 365),
        Topic(asked: #"\b(gain\w*|grow\w*)\b.{0,25}\b(enough|normal|should|fast|slow\w*|a (week|month|year)|supposed)\b|\bshould\b.{0,15}\b(weigh|gain)\b|\bhow (much|fast|quickly) (should|do|will)\b.{0,20}\b(weigh|gain|grow)\b|\bbirth ?weight\b"#,
              lists: [.growth], says: #"."#),
        Topic(asked: #"^(?!.*\bmy (\w+ )?(shots?|vaccin\w*|check)).*\b(which|what|when|next)\b.{0,20}\b(shots?|vaccin\w*|checkups?|check-ups?)\b"#, lists: [.checkups], says: #"\b(vaccines?|visits?|dose)\b"#),
    ]
}
