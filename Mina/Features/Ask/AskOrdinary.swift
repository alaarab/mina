import Foundation

/// Questions that are plainly about the log, the app or an ordinary day. Every other
/// one gets `AskSafety.ifWorried`: no list of patterns knows every way to say that
/// something is wrong, so what Ask doesn't recognise isn't taken for good news.
/// When in doubt it isn't ordinary. Pure, so it's tested.
enum AskOrdinary {
    static func isOrdinary(_ question: String) -> Bool {
        let asked = AskWords.aboutHer(question)
        guard !matches(concern, asked) else { return false }
        if matches(app, asked) || matches(entry, asked) { return true }
        guard !matches(happened, asked) else { return false }
        // "I burned dinner", "the bandage fell off": what sounded like a sign was about something else.
        if matches(self.question, asked) && matches(topics, asked) || asked != AskWords.read(question) { return true }
        // Told in a longer sentence, sleep, a feed or a birthday can be only how the story starts.
        return asked.split(whereSeparator: \.isWhitespace).count <= 10 && (matches(fondly, asked) || matches(routine, asked))
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { [concern, question, topics, app, fondly, entry, happened, routine] }

    private static func matches(_ pattern: String, _ asked: String) -> Bool { AskPatterns.matches(pattern, in: asked) }

    /// Worry, or something about her that isn't as it should be.
    private static let concern = #"\b(worr\w*|scar(ed|y)|afraid|panic\w*|freak\w*|terrified|emergency|911|hospital|urgent|\ber\b|danger\w*|serious|wrong|weird|strange|odd|oddly|unusual|suddenly|all of a sudden|hurts?|pain\w*|scream\w*|sick|ill|toxic|poison\w*|accident\w*|by mistake|something|nothing|what if|what happens|looks? like|loose|watery|runny|mucus|dry for|won't|can't|cannot|couldn't|hasn't|haven't|isn't|wouldn't|no longer|barely|hardly|stopped|stuck|too (much|many|hot|cold|long|fast|high|low|sleepy|tired)|red|blue|gr[ae]y|white|black|pale|swollen|limp|weak|stiff|floppy|breath\w*|eyes?|lips?|skin|mouth|throat|chest|head|blood(?! (tests?|type|draw|work|sugar)\b)\w*|bleed\w*|shak(es|ing|y)|all the time|help(?! (her|him|my baby|baby) (to )?(learn|grow|sleep|nap|play|crawl|walk|talk|roll|sit|stand|develop)))\b"#

    /// Something happened to her, or she did something she may be hurt by.
    private static let happened = #"\b(f[ea]ll(s|en)?(?! (back )?asleep)|roll\w* off|tumbl\w*|drop\w* (her|him)|swallow\w*|chew\w*|bit(ten)?|slid|slipped|under ?water|submerged|face ?down|(?<!\bdiaper |\bnappy )rash|vomit\w*|threw up|throw\w* up|cough\w*|fever|temp\w*|seiz\w*|jerk\w*|twitch\w*|burn(t|ed)|cut|instead of|double|twice(?! a (day|week))|again at|spill\w*|opened|empty|emptied|found (her|him|an?|the|some)|gumm(y|ies)|melatonin|hold of|handful|mouthful|missing|lick\w*|suck(ed|ing) on|pills?|cleaner|bleach|sanitizer|perfume|batter(y|ies)|magnet\w*|coins?|(bottle|pack|box|jar) of (?!(\w+ )?(milk|formula|water)))\b"#

    private static let question = #"^\W*((hey|hi|ok|okay|so|and|mina|also|please|um|just) )*(when|what|what's|how|how's|which|who|where|why|is|are|was|were|did|do|does|has|have|had|can|could|should|will|would|may|any|show|tell|give|compare|list|summari[sz]e|log|logged|last|next|longest|shortest|average|total|best)\b"#

    private static let topics = #"\b(feed(s|ings?)?|fed|nurs(e|es|ed|ing)|bottles?|breast\w*|formula|milk|pump(ed|ing)?|eat(s|en|ing)?|ate|dr(i|a|u)nk|drinking|ounces?|oz|ml|sle(ep|eps|eping|pt)|asleep|nap(s|ped|ping)?|wak(e|es|ing)|woke|awake|bed ?time|nights?|stretch|diapers?|napp(y|ies)|wets?|dirty|poop\w*|poo|pee\w*|tummy time|bath\w*|bathe|swim\w*|pool|weigh\w*|weight|height|tall|length|percentiles?|growth|gain\w*|medicine|meds|doses?|tylenol|ibuprofen|vitamins?|drops|antibiotics?|vaccin\w*|shots?|check-?ups?|appointments?|visits?|solids?|foods?|peanut butter|eggs?|snacks?|teeth\w*|tooth|burp\w*|swaddl\w*|crib|cradle cap|soap|sunscreen|detergent|wash\w*|clothes|toys?|books?|play\w*|read\w*|sing\w*|music|crawl\w*|walk\w*|roll(s|ing|ed)?|sit(s|ting)?|stand(s|ing)?|talk\w*|words?|smil\w*|learn\w*|milestones?|activit(y|ies)|develop\w*|routine|schedule|pattern|trends?|trending|week|month|today|yesterday|tonight|age|nursery|mention|pediatrician|doctor)\b"#

    private static let app = #"\b(app|apps|widgets?|export\w*|csv|pdf|back ?ups?|icloud|sync\w*|settings?|notifications?|reminders?|siri|apple watch|dark mode|screenshot|delete (an|the|this|that) (entry|feed|nap|log)|the log|log (a|an|the|it|her|his|this|that|tylenol|\d)|logged|logging|entries)\b"#

    private static let fondly = #"\b(loves?|likes|enjoy\w*|favou?rite|cute|cutest|adorable|giggl\w*|laugh\w*|proud|haha+|lol|happy|first (tooth|word|words|steps?|haircut|smile|laugh|birthday|christmas|halloween|solids?)|birthday|milestone)\b"#

    /// Said the way an entry is: "4 oz at 3", "wet diaper", "nap 2 to 3".
    private static let entry = #"^\W*((she|he|baby|we|i) )?((just|had|did|gave|has|took|ate|drank|nursed|pumped|napped|slept|a|an|another|one|log|her|his|last|green|big|\d+([.,:]\d+)?) )*(feed|bottle|nap|bath|bath ?time|diaper|poop|poo|pee|wet|dirty|oz|ounces|ml|minutes|min|hours|tummy time|bed ?time|formula|milk|breast milk|solids|breakfast|lunch|dinner|snack|both sides|left|right|left side|right side)( (at|for|from|to|till|until|this|last|today|tonight|yesterday|now|morning|night|and|on|the|left|right|side|am|pm|oz|ml|ounces|min|minutes|hours?|\d+([.,:]\d+)?(am|pm)?))*\W*$"#

    /// Feeding, sleep and diapers told and not asked, and what every baby has.
    private static let routine = #"\b(sle(ep|eps|eping|pt)|asleep|nap(s|ped|ping)?|wakes|woke|bed ?time|stretch|diapers?|napp(y|ies)|poop\w*|poo|pee|peed|burp\w*|nursed|nursing|breast ?fe\w*|pump(ed|ing)?|bottles?|formula|breast ?milk|milk|oz|ounces|ml|solids|tummy time|cluster feed\w*|latch\w*|teeth\w*|tooth|percentiles?|weight|growth|milestones?|daycare|feeds?|vaccines?|vitamins?|drops|toys?|plays|nursery|cradle cap|acne|sunscreen|clothes|colic|fuss\w*|gassy|hiccups?|sneez\w*|haircut|blood (tests?|type|draw|work)|put(ting)? (her|him) down|(hands|feet) are cold|cold (hands|feet))\b|\b(diaper|nappy) rash\b"#
}
