import Foundation

/// Questions about how she learns and grows, answered from the Guide's lists,
/// ideas and research notes (`Development`), never from copies of them.
///
/// "How can I help her talk?" goes to the model with the few notes that fit, and
/// those are shown under its answer as written: how sure the research is, and its
/// cautions, then don't depend on how a small model put it.
///
/// "She isn't rolling yet", "she stopped babbling", "is she behind?" don't go to
/// the model at all. It could say she's fine, and nothing here could stop it. The
/// lists and `Development.ifNotYet` answer those, word for word. Pure, so it's tested.
enum AskDevelopment {
    struct Found {
        /// She isn't doing something, has stopped, or a parent wonders if she should be.
        var notYet = false
        /// She may be hurt or ill too. Then nothing about play belongs in the answer.
        var unwell = false
        /// The answer is the guide's words alone.
        var asWritten = false
        /// From the lists, with the age: "By 6 months: laughs."
        var milestones: [String] = []
        var ideas: [String] = []
        var notes: [Development.Note] = []

        /// Shown above everything but a warning sign.
        var notYetLines: [String] { notYet ? milestones + [Development.ifNotYet] : [] }
    }

    /// Something to tap that shows Ask can do this. It finds ideas at every age.
    static let starter = "How can I help her learn?"

    static func find(for question: String, birthDate: Date?, on date: Date = .now, calendar: Calendar = .current, in region: HelpRegion) -> Found? {
        let asked = AskWords.read(question)
        let current = Development.checklist(birthDate: birthDate, on: date, calendar: calendar)
        var found = Found()
        found.notYet = wonders(asked) && !(matches(howMuchSheMoves, in: asked) && !matches(countable, in: asked))

        // About the parent, so her age and her bumps don't matter.
        if matches(parents, in: asked) || AskQuestions.cantTakeIt.contains(where: { matches($0, in: asked) }) {
            found.asWritten = true
            found.notes = Development.notes.filter { $0.id == "parents" }.map(region.note)
            return found
        }
        if mayBeUnwell(asked) || !AskEmergencies.topics(for: asked, ageDays: birthDate.map { ChildAge.days(birthDate: $0, on: date, calendar: calendar) }, in: region).isEmpty {
            guard found.notYet else { return nil }
            found.unwell = true
            found.asWritten = true
            return found
        }
        // Awake at night and not knowing her parents is no skill she lacks, and a climb over the crib's side none to practice.
        guard !matches(halfAwake, in: asked), found.notYet || !matches(noSkill, in: asked) else { return nil }
        found.asWritten = found.notYet

        // "When did she last roll over?" is for the log, and "she played a lot, is
        // she eating enough?" isn't about play.
        let forTheLog = matches(#"\bdid\b"#, in: asked) || matches(onTheLog, in: asked), counted = matches(countable, in: asked)
        let topics = topics.filter { topic in matches(topic.asked, in: asked) && (found.notYet || !forTheLog && !(topic.isCasual && counted)) }
        guard found.notYet || !topics.isEmpty else { return nil }

        found.milestones = listed(asked, near: current.month)
        if found.milestones.isEmpty, found.notYet || topics.contains(where: \.isBroad) { found.milestones = overview(current) }
        // Ideas about what was asked, or all of them for a question about nothing in particular.
        let about = topics.compactMap(\.ideas)
        if found.notYet || !counted { found.ideas = Array(current.ideas.filter { idea in about.contains { matches($0, in: idea) } }.prefix(3)) }
        if about.isEmpty, topics.contains(where: \.isBroad) { found.ideas = current.ideas }
        for id in topics.flatMap(\.notes) where found.notes.count < 2 && !found.notes.contains(where: { $0.id == id }) {
            found.notes += Development.notes(month: current.month).filter { $0.id == id }.map(region.note)
        }
        let isEmpty = found.milestones.isEmpty && found.ideas.isEmpty && found.notes.isEmpty
        return isEmpty ? nil : found
    }

    // MARK: For the model

    static let rules = """
    This question is about how she learns and grows. Answer it from the development notes in DATA, not from anything else you know. \
    Each research note says how sure it is: say so too, in the note's own words, and keep its cautions. \
    When a note says "A link, not proof", say "is linked with"; never say it causes, improves or leads to anything. \
    The lists say what most children do by an age. Never say she is fine, normal, on track, ahead, behind or delayed; that is for her clinician.
    """

    /// The notes as the model reads them. Whole or not at all: a caution is
    /// often a note's last sentence.
    static func data(_ found: Found) -> [String] {
        var lines = ["Development notes from the Guide, for her age:"]
        if !found.milestones.isEmpty { lines += [Development.aboutMilestones] + found.milestones }
        if !found.ideas.isEmpty { lines.append("Ideas: " + found.ideas.joined(separator: " ")) }
        lines += found.notes.map { "Research note, \($0.title) (\($0.evidence.rawValue)). \(inFull($0))" }
        return lines
    }

    /// A note as it's read aloud, in the order Ask shows it.
    static func inFull(_ note: Development.Note) -> String {
        "Try this: \(note.tryThis) What they found: \(note.found) How sure is this? \(note.howSure)"
    }

    // MARK: Is she doing it yet?

    /// What the lists are about, as a parent and the lists both put it. A word
    /// here finds its milestones, and "isn't", "stopped" or "should she be" next
    /// to it brings up `ifNotYet`.
    private static let skills = [
        #"\bsmil"#, #"\blaugh|\bchuckl|\bgiggl"#, #"\bsqueal|\braspberr"#,
        #"\bbabbl|\bcoo(s|ing|ed)?\b|\bmak(e|es|ing) (\w+ )?(sounds?|nois\w*)\b"#,
        #"\btalk|\bspeak|\bwords?\b|\bsay(s|ing)?\b|\bmama\b|\bdada\b|\bsentences?\b"#,
        #"\beye contact\b|\blook(s|ing)? (at|up at|toward) (me|you|us|your|my|her|people|faces?|anyone)\b"#,
        #"\blook(s|ing)? (for|at)\b|\bwatch(es|ing)?\b|(?<!on )\btrack(s|ing)?\b|\bfocus|\blikes? to look\b|\bmirror\b"#,
        #"\b(her|his|by) name\b|\bwhen (i|we) call\b"#, #"\bfollow(s|ing)?\b"#,
        #"\brespond(s|ing)?\b|\breact(s|ing)?\b|\bhear(s|ing)?\b|\bnotic(es?|ing)\b|\bturn(s|ing)? (to|toward|her|his|when)\b"#,
        #"\bunderstand|\brecogni[sz]|\bknows? (who|familiar|people|us|me|you|she)\b|\bhappy to see\b|\bshy\b"#,
        #"\bhead (up|control|steady)\b|\b(hold|lift|rais|support)(s|es|ing|e)? (up )?(her|his) head\b"#,
        #"\bpush(es|ing)? (herself |himself )?up\b"#, #"\broll(s|ing|ed)?\b"#, #"\bcrawl"#, #"\bsit(s|ting)?\b"#,
        #"\bstand(s|ing)?\b(?! (it|her|him|the|this|that|being|when)\b)|\bpull(s|ing)? (herself |himself )?(up|to stand)\b|\bcruis"#,
        #"\bwalk|(?<!one-)(?<!two-)\bsteps?\b|\btoddl(es|ing)\b"#, #"\brun(s|ning)?\b(?! (a|an|out|low)\b)"#, #"\bjump"#, #"\bclimb"#, #"\bkick"#,
        #"\bmov(e|es|ing)\b"#, #"\breach(es|ing)?\b(?! (her|the|a) (goal|target))|\bgrab(?!\w* (\w+ )?toys? (from|away)\b)|\bgrasp|\bswing(s|ing)? (her|his)\b"#,
        #"\bhold(s|ing)? (a|an|her|his|on|onto|something|things|toys?|objects?)\b(?! (bottle|milk|pee|poop|head))|\bpick(s|ing)? (\w+ ){0,5}up\b|\bpincer|\brak(es|ing)\b"#,
        #"\bopen(s|ing)? (her|his) (hands?|fists?|mouth)\b|\b(hands?|things|toys?) (to|in|into) (her|his) mouth\b|\bclos(es|ing) (her|his) lips\b"#,
        #"\bpoint(s|ing)?\b"#, #"\bwav(es?|ing)\b"#, #"\bclap"#, #"\bgestur"#, #"\blift(s|ing)? (her|his) arms\b"#, #"\bhug|\baffection|\bcuddl"#,
        #"\bplay(s|ing)?\b|\bpeekaboo|\bpretend"#, #"\bcop(y|ies|ying)\b|\bimitat|\bmimic"#, #"\bshow(s|ing)? (you|me|us|affection|several|emotions?|expressions?)\b"#,
        #"\bstack|\bbang(s|ing)?\b|\bput(s|ting)? (something|things|toys?|blocks?) in\b"#, #"\bscribbl|\bdraw(s|ing)?\b"#,
        #"\bspoon|\bfork|\bfeed(s|ing)? (herself|himself)\b|\bdrink(s|ing)? from\b"#,
        #"\bdress|\bclothes\b|\bwash|\bputs? (her|his) hands out\b"#, #"\btr(y|ies|ying) (to use|switches)\b|\bus(es|ing) (objects|her hands|his hands)\b|\bsolv"#,
        #"\bask(s|ing)? (who|what|questions?)\b|\bnam(es|ing) things\b|\b(at least )?one color\b|\bcolors\b"#,
        #"\bturn(s|ing)? (book )?pages\b|\bstrings\b|\btwist"#, #"\bavoid(s|ing)? touching\b"#, #"\bmilestones?\b"#,
    ]
    private static let skill = "(?:" + skills.joined(separator: "|") + ")"

    /// Words that can stand between "isn't" and "rolling" without changing whose rolling it is.
    private static let between = "(?:(?:really|even|quite|fully|just|still|yet|ever|always|all|that|at|so|very|much|seem|seems|seeming|to|be|been|being|want|wanting|try|tries|tried|trying|start|started|starting|begun|begin|able|learn|learned|learning|figured|out|mastered|know|known|how|showing|show|shown|any|sign|signs|of|interest|interested|in|do|does|doing|done|make|makes|making|made|have|has|had|having|get|gets|getting|got|gotten|take|takes|taken|taking|turns|say|says|saying|said|eat|eats|eating|drink|drinks|with|on|using|use|used|the|a|an|her|his|own|she|he|she's|he's|is|it|first|real|clear|many|lots|as|both|meeting|meet|hit|hitting|two|several|some|off|combine|combines|few|least|bring|brings|blow|blows|support|supports|call|calls|parent|put|puts|help|helps|you|uses|shows|knows|steps)\\W+){0,7}"
    /// "I don't talk to her enough" isn't about what she can do.
    private static let notAParent = #"(?<!\b(?:i|we|you|i'm|we're|i am|we are|i've|we've) )"#
    private static let not = #"(?:not|no|never|isnt|doesnt|cant|cannot|wont|hasnt|arent|havent|\w+n't(?<!didn't)(?<!wasn't)(?<!shouldn't)(?<!wouldn't)(?<!couldn't)|unable|stopped|stops|quit|quits|lost|losing|loses|forgot|forgotten|no longer|used to|barely|hardly|rarely|struggles|struggling|trouble|yet to)"#

    private static let wondering = [
        // "She isn't rolling over", "still no words", "she stopped smiling".
        "\(notAParent)\\b\(not)\\W+\(between)\(skill)",
        "\\bdidn't\\W+\(between)\(skill).*\\b(?:yet|any ?more)\\b",
        "\\b(?:not yet|stopped (?:doing|it)|any ?more|any longer|went backwards?)\\b.*\(skill)",
        "\(skill).*\\b(?:not yet|not any ?more|any ?more|any longer|no longer|stopped(?=\\s*(?:$|[.,!?;]|doing|now|completely|again|last|this|since|about|a|\\d))|now (?:she|he) (?:doesn't|won't|can't|isn't))\\b",
        #"\bonly (?:says?|saying|has|uses|using|knows|a few|one|two|\d+)\b.{0,20}\bwords?\b"#,
        #"\bhow many words (is|are|do|does|would)\b"#,
        #"\b(?:nobody|no one|can't|cannot|can hardly|can barely|hard to|only (?:i|we) can) (?:\w+ )?understand (?:\w+ )?(?:(?:her|him)(?=\W*$|[.,!?;]| (?:words?|speech|talking|when|at all|yet|most)\b)|what (?:she|he)(?:'s| is)? (?:says|say|saying)\b)"#,
        // "I don't think she's crawling", "we haven't heard any words", "I can't get her to laugh".
        "\\b(?:i|we)\\b.{0,12}(?:\\bnot|n't|\\bnever)\\W+(?:\\w+\\W+)?(?:think|believe|see|seen|hear|heard|notice|noticed|sure|get|gotten)\\W+(?:\\w+\\W+){0,6}?\(skill)",
        // Named only as "it".
        "\\b\(not)\\W+\(between)(?:do|doing) (?:it|that|this|these|those|any of)\\b.*\\b(?:yet|any ?more)\\b",
        "\\bstopped doing (?:it|that|this|things|something)\\b",
        #"\b(?:can't|cannot|doesn't|won't|isn't) (?:\w+ ){0,3}(?:any ?more|any longer)\b.*\bused to\b|\bused to\b.*\b(?:do|does) (?:it|that)\b"#,
        // "Should she be sitting?", "when do babies walk?"
        "\\b(?:should|shouldn't|supposed to)\\W+(?!(?:i|we)\\b)(?:[\\w'-]+\\W+){0,4}?\(between)\(skill)",
        #"\bshould\W+(?!(?:i|we)\b)(?:[\w'-]+\W+){1,6}?be (?:doing(?! tummy)|able to)\b"#,
        "\\bwhen (?:do|does|will|would|should|can|could|might|is|are)\\W+(?!(?:i|we)\\b)(?:[\\w'-]+\\W+){1,6}?\(skill)",
        "\\b(?:what age|how old|how early|how soon)\\b(?!.{0,20}\\b(?:i|we)\\b).*\(skill)",
        "\(skill).{0,20}\\bshould\\W+(?!(?:i|we)\\b)(?:[\\w'-]+\\W+){1,3}?(?:be|have|know|say|do)\\b",
        "\\b(?:does|is|can) (?:she|he)\\b.{0,20}\(skill).{0,20}\\b(?:enough|normal|normally|properly|okay|ok|well|right)\\b",
        "\\bis (?:it|that|this) (?:normal|typical|unusual|weird|strange|concerning)\\b.{0,50}\(skill)",
        // Asked outright.
        #"\b(?:she|he) (?:can|could) (?:hear|see)\b|\b(?:can|could) (?:she|he) (?:hear|see)\b|\bdeaf|\b(?:hearing|vision|eyesight)\b"#,
        #"\b(?:speech|language|motor|social|development\w*|milestones?) (?:delay|regress)|\bdelay\w* (?:speech|language|development|milestone)|\blate (?:talker|walker|bloomer|to (?:talk|walk|crawl|sit|smile|roll))"#,
        #"\bautis"#, #"\bdevelopmental(?:ly)?\b.*\b(?:screen|normal|delay|behind|problem|disab)"#,
        #"\bdevelop(?:ing|ment)\b(?: is| going)? (?:\w+ )?(?:normal|ok|okay|well|fine|right|properly|typical|slow|late)|\bis (?:her|his) development\b"#,
        #"\b(?:is|are|has|have|did|does|do|she's|he's)\b.{0,25}\b(?:meet|meeting|met|hit|hits|hitting|reached|reaching|miss|missed|missing)\b.{0,20}\bmilestones?\b"#,
    ]
    /// Said of milk and sleep as often as of her.
    private static let judging = #"\bbehind\b|\bon track\b(?!.{0,12}\b(?:today|so far)\b)|\bdelayed\b|\bregress(?:ed|ing)\b"#
    private static let countable = #"\b(?:milk|feed|fed|feeds|feeding|eat|eating|formula|bottles?|nurs\w+|ounces?|oz|ml|a?sleep\w*|naps?|napping|nights?|weigh\w*|weight|grow\w*|height|percentiles?|diapers?|wet|poop\w*|vaccin\w*|shots?|checkups?|goals?|targets?|ears?|schedule|solids?)\b"#
    private static let halfAwake = #"^(?=.*\b(wak(e|es|ing)|woke|sleep\w*|asleep|nights?|nap)\b)(?=.*\b(scream\w*|terror\w*|cr(y|ies|ying)|shriek\w*)\b).*\b(know|knows|recogni[sz]e\w*|see|sees|look|looks|respond\w*|notice\w*)\b"#
    private static let noSkill = #"\bclimb(s|ed|ing)? (out|over|off)\b|\bclimb(s|ed|ing)? .{0,20}\b(gate|rail(ing)?|crib|fence)\b|\b(tip ?)?toes?\b.{0,20}\bwalk|\bwalk\w*\b.{0,20}\b(tip ?)?toes?\b|\bstutter\w*|\bstammer\w*|\bstuck on (\w+ )?words?\b|\brepeats? (the )?(first |same )?(sounds?|words?|syllables?)\b"#
    /// How much of it is good for her, not whether she can.
    private static let howMuchSheMoves = #"^(?!.*\b(water|drinks?|drinking|wear\w*|was|were|has|today|yesterday)\b).*(\b(how (much|long|often|many (hours|minutes))|enough|needs?|every day|each day|daily|a day)\b.{0,40}\b(active|activity|exercis\w*|run(ning)? (around|outside)|outside|outdoors)\b|\b(active|exercis\w*|run(ning)? around|outside|outdoors)\b.{0,20}\b(enough|every day|each day|daily|a day)\b)"#
    private static let sharing = #"\bshar(e|es|ing)\b(?! (a |the |our |my |her |his )?(bed|room|bath|bottle|cup|drink|food|log|app)\b)|\b(grab|snatch|tak)\w* (\w+ )?toys? (from|away)\b|\btak(e|es|ing) turns\b|\b(fight|argu|squabbl)\w* (\w+ )?over\b"#
    /// "What milestones has she reached?" is on the log.
    private static let onTheLog = #"\b(?:what|which|how many|last|latest|recent)\b.{0,20}\bmilestones?\b.{0,25}\b(?:she|he|we|i|log|logged)\b(?!.*(?:\bnot\b|n't\b))(?<!should she)(?<!should he)"#

    private static func wonders(_ asked: String) -> Bool {
        guard !matches(onTheLog, in: asked) else { return false }
        return wondering.contains { matches($0, in: asked) }
            || matches(judging, in: asked) && !matches(countable, in: asked)
    }

    /// The milestones about what was asked, from whichever lists have them: the
    /// one she is past matters as much as the one coming up. Youngest first.
    private static func listed(_ asked: String, near month: Int) -> [String] {
        let named = skills.filter { matches($0, in: asked) }
        let all = Development.checklists.flatMap { list in list.milestones.flatMap(\.items).map { (month: list.month, item: $0, label: list.label($0)) } }
        var kept: Set<String> = []
        for skill in named {
            let nearest = all.filter { matches(skill, in: $0.item) }.sorted { abs($0.month - month) < abs($1.month - month) }
            for milestone in nearest.prefix(named.count == 1 ? 3 : 2) where kept.count < 4 { kept.insert(milestone.label) }
        }
        return all.map(\.label).filter(kept.contains)
    }

    /// Her whole list, a line for each area.
    private static func overview(_ list: Development.Checklist) -> [String] {
        list.milestones.map { "By \(list.age), \($0.area.title.prefix(1).lowercased() + $0.area.title.dropFirst()): \($0.items.joined(separator: "; "))." }
    }

    // MARK: What helps

    private struct Topic {
        let asked: String
        /// Notes that bear on it, most useful first.
        let notes: [String]
        /// Words in the ideas that go with it.
        var ideas: String?
        /// Said in passing often enough that a question about milk or sleep isn't about it.
        var isCasual = false
        /// About nothing in particular: her whole list, and every idea.
        var isBroad = false
    }

    /// Most particular first: only two notes fit.
    private static let topics = [
        Topic(asked: howMuchSheMoves, notes: ["movement"], ideas: #"\bmov(e|es|ing)\b|\brun\b"#, isCasual: true),
        Topic(asked: sharing, notes: [], ideas: #"\bother children\b|\bplaydate\b"#),
        Topic(asked: #"\bpremature|\bpreemie|\bpreterm|\bborn\b.{0,25}\bearly\b|\bweeks early\b|\b(adjusted|corrected) age\b|\bdue date\b"#, notes: ["early"]),
        Topic(asked: #"\btummy time\b|\bon(to)? (her|his) (tummy|belly|stomach)\b|\bhead (up|control|steady)\b|\b(hold|lift|rais)\w* (up )?(her|his) head\b"#, notes: ["tummy"], ideas: #"\btummy|\bchest\b"#),
        Topic(asked: #"\bbilingual|\bmultilingual|\b(two|2|three|second|both|multiple|other|another|different|foreign|our|my) languages?\b|\bmore than one language|\bspanish\b"#, notes: ["languages"], ideas: #"\bsay\b|\btalk"#),
        Topic(asked: #"\bread(ing)? (to|with|aloud|together|her|him|books?|stories|a)\b|\bbooks?\b|\bstor(y|ies)\b|(?<!temperature |temp |thermometer )\breading\b"#, notes: ["reading"], ideas: #"\bread\b|\bstor(y|ies)\b"#),
        Topic(asked: #"\bscreens?\b|\btv\b|\btelevision|\btablets?\b|\bipad\b|\bcartoons?\b|\byoutube|\bvideos?\b|\bfacetime\b"#, notes: ["screens"]),
        Topic(asked: #"\bpeanut|\bnuts?\b|\ballerg|\beggs?\b"#, notes: ["allergens"]),
        Topic(asked: #"\btalk(s|ing)?\b(?! (about|(to|with) (the|a|an|our|my|his|her) (doctor|pediatrician|nurse|clinician)))|\bspeak|\bspeech|\bwords?\b|\bbabbl|\bcoo(s|ing)?\b|\blanguage|\bcommunicat|\bmama\b|\bdada\b|\bparentese\b|\bvocabular|\bmak(e|es|ing) (\w+ )?sounds\b"#,
              notes: ["talk", "parentese"], ideas: #"\bsounds?\b|\bsay\b|\bwords?\b|\btalk|\bname what\b|\bconversation|\bask\b"#, isCasual: true),
        Topic(asked: #"\broll(s|ing)?\b|\bcrawl|\bwalk|\bsit(s|ting)?\b|\bstand(s|ing)?\b|\bpull(s|ing)? up\b|\bcruis|\bclimb|\bjump|\bmotor\b|\bmuscle|\bstrength|\bstronger\b|\bexercis|(?<!bowel )\bmovement\b|\bbouncer|\bstroller"#,
              notes: ["movement", "tummy"], ideas: #"\btummy|\bcrawl|\broll|\bfloor\b|\breach|\bstretch|\bpull\b|\bmov(e|es|ing)\b|\bjump|\bclimb|\brun\b|\bposition\b"#, isCasual: true),
        Topic(asked: #"\bsmil|\blaugh|\bgiggl|\beye contact\b|\bwav(es?|ing)\b|\bclap|\bpoint(s|ing)\b|\bpoint (at|to)\b|\b(her|his) name\b|\bstrangers?\b|\bbond(ing)?\b"#,
              notes: ["talk"], ideas: #"\bsmile|\bface\b|\blooks?\b|\bpeekaboo|\bpoints\b|\binterests?\b|\bplay"#, isCasual: true),
        Topic(asked: "^(?!.*(" + sharing + ")).*(" + #"(?<!\b(ready|up|awake) to )\bplay|\btoys?\b|\bgames?\b|\bsensory\b|\bpuzzles?\b)"#, notes: ["play"], ideas: #"\bplay|\btoys?\b|\bblocks\b|\bpretend|\bpuzzles\b|\bpeekaboo|\bsong|\bsing\b"#, isCasual: true),
        Topic(asked: #"\bdevelop|\bmilestone|\blearn|\bbrain|\bstimulat|\bsmart|\bactivit|\bhelp (her|him) grow\b|\b(do|doing) with (her|him|a|my)\b|\b(rainy|snow) days?\b|\bbored\b|\b(do|play|stuck|things|ideas) (inside|indoors)\b|\bfun (stuff|things|ideas)\b|\bkeep (her|him) (busy|entertained|occupied)\b"#, notes: ["play", "talk"], isBroad: true),
    ]

    private static let parents = #"\bpostpartum (depress|anxi|blues|mood|psychosis|rage)|\bppd\b|\bdepress|\bbaby blues\b|\bsuicid|\bkill (myself|her|him)\b|\b(hurt|hurting|harm|harming) myself\b|\b(i|i'll|i'm|i'd|i might|i could|i want to|going to|afraid i'll) (hurt|harm|shake|hurting|shaking) (her|him|the baby|my baby)\b|\bdon't want to (live|be here)\b|\bcan't (cope|do this any ?more|go on)\b|\b(i'm|i am|i feel|feeling)( \w+){0,2} (hopeless|worthless|numb)\b|\b(i'm|i am|i feel|i've been|i have been)( (so|very|really|always|just|constantly|feeling|still|often|too))* (sad|down|empty|miserable|overwhelmed|anxious|low|lonely)\b|\bi( just)? (cry|sob|worry|panic) (all|every|constantly|a lot|so (much|often)|for no)|\bi (can't|cannot|don't) (stop (crying|worrying)|enjoy (anything|her|him)|feel (anything|close|connected|bonded))\b|\b(not|don't|can't) bond\w* with (her|him|the baby|my baby)\b"#

    /// A fall, something swallowed, a reaction, a fever: she may be hurt or ill.
    private static let unwell = #"\bf(ell|all(s|en|ing)?)\b(?! ((back|right|fast|straight|sound) )?(asleep|to sleep|behind)\b)|\bhit(s|ting)? (her|his) head\b|\bbump(ed|s|ing)? (her|his) (?!(bottle|cup|toys?|spoon)\b)|\bbumped\b|\ba (\w+ )?bump\b|\binjur|\b(she|he|is|be|got|gets|getting|it|her \w+|his \w+|herself|himself)( \w+)? hurt(s|ing)?\b|\bpain(s|ful)?\b|\bbleed|\bblood(?! (tests?|type|sugar|work|draw|sample|pressure|oranges?)\b)|\bbruis|\bbroken?\b|\bswallow|\bchok|\bgag|\bpoison|\b(button|coin) (batter|cell)|\bburn(s|ed|t)?\b|\bdrown|\bseiz|\bconvuls|\btwitch|\bjerk|\bshak(es|ing)\b(?! (her|his|a|the|toys?|rattles?)\b)|\bstiff|\bfaint|\bpassed out\b|\bunconscious|\bunresponsive|\blimp\b|\bfloppy|\blethargic|(?<!\bdiaper |\bnappy )\brash|\bhives|\bswell|\bswollen|\breaction|\breacted\b|\bbreath(?!able)|\bwheez|\bgasp|\bfever|\btemperature|\bvomit|\bthrow(s|ing)? up\b|\bthrew up\b|\bdiarrhea|\bsick\b(?! of\b)|\bill\b|\bjaundice"#

    static func mayBeUnwell(_ asked: String) -> Bool { matches(unwell, in: AskWords.aboutHer(asked)) }

    /// Every pattern above, to have them ready before the first question.
    static var patterns: [String] {
        [halfAwake, noSkill, howMuchSheMoves, onTheLog, parents, unwell, judging, countable, #"\bdid\b"#] + wondering + skills + topics.map(\.asked) + topics.compactMap(\.ideas)
    }

    private static func matches(_ pattern: String, in text: String) -> Bool { AskPatterns.matches(pattern, in: text) }
}
