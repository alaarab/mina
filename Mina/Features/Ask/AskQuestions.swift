import Foundation

/// The answers under "Questions parents ask" (`ParentQuestions`) that a question is about, word for word and
/// instead of Ask's own: whether a cough medicine is safe is not for a small model to settle, nor what to do
/// when a parent can't take any more. Pure, so it's tested.
enum AskQuestions {
    /// One answer as Ask shows it.
    struct Answer: Equatable {
        let title: String
        let lines: [String]
    }

    /// At most two, in the order of the screen, and only those for her age. Without a birthday she may be a newborn.
    ///
    /// Beside whom to call for an emergency only what was asked: to a parent who tells of one, sunscreen is for later. The one
    /// for a parent who can't take any more is there in any case, and so is the one on tantrums where she bangs her head in one.
    static func answers(for question: String, birthDate: Date?, isEmergency: Bool = false, on date: Date = .now, in region: HelpRegion) -> [Answer] {
        // `aboutHer` leaves out what a parent says of themselves.
        let asked = AskWords.read(question), months = MilkStorage.months(birthDate: birthDate, on: date)
        let isOther = isEmergency && !matches(asks, asked) || matches(forTheLog, asked)
        let found = ParentQuestions.at(months: months).filter { question in
            (question.id == ParentQuestions.tooMuch.id || question.id == ParentQuestions.tantrums.id && matches(AskToddler.bangsHerHead, asked) || !isOther) && (words[question.id] ?? []).contains { matches($0, asked) }
        }
        // Who can't take the crying any more has tried what calms her.
        let isTooMuch = found.contains { $0.id == ParentQuestions.tooMuch.id }
        return found.filter { !isTooMuch || $0.id != ParentQuestions.calming.id }
            .filter { $0.id != ParentQuestions.picky.id || !AskToddler.isMoreThanPicky(asked) }.prefix(2)
            .map { Answer(title: $0.title, lines: $0.lines(months: months, in: region)) }
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { words.values.flatMap { $0 } + [asks, forTheLog] }

    private static func matches(_ pattern: String, _ asked: String) -> Bool { AskPatterns.matches(pattern, in: asked) }

    private static let asks = #"^\W*((so|and|but|also|hi|hey|ok|okay) )?(will|would|can|could|should|may|is|are|do|does|what|how|when|where|why|which|who)\b"#
    /// "How many times did she spit up" and "when were her last shots" are for the log, not "why did she bite me".
    static let forTheLog = #"(?<!\bwhy )\bdid \w+|\bhow (much|many|often|long) (has|have|had|was|were)\b|\bhow (much|many)\b.*\b(today|yesterday|so far|last (night|week)|this (week|month))\b|\bwhen (was|were)\b|\b(average|trends?|trending|logged|on the log)\b"#

    // MARK: Words

    private static let her = #"(her|him|the baby|my baby|the kid|my (daughter|son|child|toddler))"#
    private static let she = #"(she|he|she's|he's|baby|toddler|daughter|son|child|kid)"#

    /// The parent, and not "I can't take her temperature". The note on looking after yourself goes with these (`AskDevelopment`).
    static let cantTakeIt = [
        #"\b(i|we) (just |really |honestly |simply )?(can't|cannot|can not|can barely|can hardly|couldn't) (take|handle|stand|bear|deal with|cope with) ((it|this|that|her|him)( all)?( any ?more| any longer| right now| tonight)?\W*$|(it|this|that|her|him) any ?(more|longer)\b|(all )?(of )?(the|this|that|her|his|my baby's) (\w+ ){0,2}(cry|scream|fuss|whin)\w*)"#,
        #"\b(i|we) (just |really )?(can't|cannot|can not) (cope|go on|do (this|it) any ?more)\b"#,
        #"\b(might|could|going to|gonna|want to|wanna|about to|feel like|afraid (i'll|i will|i might|of)|scared (i'll|i will|i might|of)|afraid i|scared i) (\w+ )?(hurt|hit|harm|throw|slap|smack|shak|yell at|scream at)(e|t?ing)? "# + her + #"\b"#,
        #"\b(i'm|i am|we're|we are|i) (\w+ )?(losing|lose|lost) (it\W*$|it (with|when|because)|my (mind|temper|patience|cool|shit))|\bat (the|my|our) (end of my rope|wits?'? end|wit's end|breaking point|limit)\b"#,
        #"\b(i'm|i am|i get|i feel|getting|feeling|we're) (so |really |very |too )?(angry|mad|furious|enraged|frustrated) (at|with) "# + her + #"\b|\b(i'm|i am|i get|i feel) (so |really |very )?(angry|mad|furious|enraged|frustrated)\b.{0,30}\bcr(y|ies|ying)\b"#,
    ]

    private static let fightsIt = #"\b(won't|will not|doesn't|does not|refus\w*|hates?|fights?|fighting|scream\w*|cr(y|ies|ying)|bit(es|ing)?|chew(s|ing)?|struggl\w*|battle|let me|lets? (us|me)|tantrums?|clamps?|hard|get (her|him) to|kicks?|impossible|never)\b"#
    private static let daycare = #"\b(day ?care|pre-?school|nursery|child ?care|creche|kindergarten|school)\b"#
    /// Sent there or kept home. "She came back from daycare with a cold" is not that.
    private static let going = #"\b(go|goes|going|send|sending|take|taking|bring|bringing|return|returning|back|attend|allowed|keep|keeping)\b(?!.{0,20}\bfrom\b)"#
    private static let unwell = #"(?<!\bi'm )(?<!\bi am )(?<!\bi have a )(?<!\bi have )\b(colds?|runny nose|snot\w*|sniffles|cough\w*|sneez\w*|stuffy|congest\w*|sick|ill|fever|virus|contagious|vomit\w*|threw up|diarrhea)\b"#

    /// "Can I drink coffee while breastfeeding" is about a parent's own cup.
    private static let notMine = #"^(?!.*\b(nursing|breast ?feed\w*|pumping|pregnan\w*|i (\w+ )?(drink|need|have))\b)"#

    /// By the question's id. A word with an everyday use needs a second one beside it, as in `AskEmergencies`.
    private static let words: [String: [String]] = [
        "too-much": cantTakeIt + [
            AskEmergencies.shaken, #"\bshak(e|ing) (a baby|babies|"# + her + #")\b(?! (?!when|if|because|to|and|or|so|hard|really|a (bit|little)|by|once|even)\w)|\bshaken baby\b"#,
            #"\b(walk|walking|step|stepping) away\b.{0,40}\b(cr(y|ies|ying)|scream\w*)\b|\bcr(y|ies|ying)\b.{0,40}(?<!\b(when|if|whenever|time|once) i )\b(walk|walking|step|stepping) away\b|\b(leave|leaving) "# + her + #" (alone )?(to |when (she|he)('s| is) )?cry(ing)?\b"#,
        ],
        "calming": [
            #"\b(calm|sooth|settl|comfort|consol|quiet)(e|es|ed|ing|s)? (down )?("# + her + #"|a (\w+ )?(baby|newborn|infant)|(the|a|her|his) (cry\w*|fuss\w*))\b"#,
            #"\bcolic(ky|s)?\b|\bfussy (baby|period|phase|time|evening|every|all|at|in the)\b|\b(is|she's|he's|gets?|getting|so|very|always|really) fussy\b|\bfuss(es|ing)\b|\bwitching hour\b|\bpurple crying\b"#,
            #"\bcr(y|ies|ying)\b.{0,30}\b(so (much|often|hard)|a lot|all the time|for no reason|every (evening|night|day)|constantly|always|all (day|night|evening)|non-?stop|for hours|\d+ hours|in the evenings?)\b"#,
            #"\bwhy (does|is|do|won't|did|are)\b.{0,15}\bcry(ing)?\b|\b(won't|doesn't|can't|never|not) (stop|quit) crying\b|\b(keeps?|kept) (on )?crying\b|\b(stop|end|ease|help with|reduce) (the |her |his |a baby('s)? |"# + her + #" (from )?)?crying\b|\bget "# + her + #" to (stop crying|settle|calm)\b"#,
            #"\bgripe water\b|\bgas (drops|pains?|relief)\b|\bsimethicone\b|\bmylicon\b|\bgassy\b|\b(has|with|have|help|relieve|lots of|trapped|from|her|his) gas\b"#,
        ],
        "sun-heat-water": [
            #"\bsun ?(screen|burn\w*|block|hat|light|shine|tan\w*)\b(?!.{0,25}\bin(to)? (her|his) eyes?\b)|\bspf\b|\b(in|into) (the )?(direct )?sun\b|\b(at|to) the beach\b"#,
            #"\b(hot|heat|humid) (days?|weather|waves?|summer|outside|car)\b|\bheat ?(stroke|exhaustion)\b|\b(in|from|this|the) (summer |extreme )?heat\b(?! rash)|\b(too|so|really|how) hot\b.{0,20}\b(outside|out|for (a|her|his|my) (baby|walk))\b|\boverheat\w*\b.{0,20}\b(outside|car|stroller|walk)\b"#,
            #"\bparked car\b|\b(leave|leaving|left) "# + her + #"( (alone|unattended|asleep|sleeping|by (herself|himself)|for \w+( \w+)?))* (in|near|by) (the |a )?(car|bath|bathtub|tub|sink|water|pool)\b|\b(alone|unattended) (in|near|by) (the |a )?(car|bath|bathtub|tub|sink|water|pool)\b|\b(bath|bathtub|tub|pool|car)\b.{0,25}\b(alone|unattended|unsupervised|by (herself|himself)|for a (minute|second|moment|sec))\b|\bbath ?(time)? safe\w*|\b(water|pool|sun|heat) safety\b|\b(prevent|avoid|risk of) drowning\b"#,
        ],
        "after-shots": [
            #"\b(99|10[0-4])([.,]\d+)?\b.{0,20}\b(after|since|from) (\w+ )?(shots?|vaccin\w*|immuni[sz]\w*)\b"#,
            #"\b(shots?|vaccin\w*|immuni[sz]\w*|jabs?|mmr|dtap|rotavirus)\b.{0,60}\b(normal|reaction\w*|side effects?|fever\w*|temperature|sore\w*|swollen|swelling|red|redness|lump|bump|fuss\w*|cr(y|ies|ying)|sleepy|sleep(s|ing)? (more|a lot|so much)|tired|hurts?|pain\w*|rash|tylenol|legs?|thighs?|arm|hot|expect|afterwards?|help|vomit\w*)\b"#,
            #"\b(normal|reaction\w*|side effects?|fever\w*|temperature|sore\w*|swollen|swelling|red|redness|lump|bump|fuss\w*|cr(y|ies|ying)|sleepy|sleep(s|ing)?|tired|hurts?|pain\w*|rash|tylenol|hot|expect|help|vomit\w*|happens)\b.{0,40}\b(after|from|since|to|of|following|with|because of) (\w+ )?(\w+ )?(\w+[- ])?(shots?|vaccin\w*|immuni[sz]\w*|jabs?|mmr|dtap)\b"#,
        ],
        "cold": [
            #"\b(stuffy|stuffed|blocked|runny|clogged|plugged|congested|snotty)( up)? (nose|nostrils?)\b|\bnose\b.{0,20}\b(stuff(y|ed)|blocked|runny|runs|running|clogged|plugged|drip\w*|congested|snot\w*)\b|\bstuffed up\b|\bcongest(ed|ion)\b|\bsnot(ty)?\b|\bboogers?\b|\bsniffles\b|\bmucus\b(?!.{0,20}\b(poop|stools?|diaper))"#,
            // Hers, not "I have a cold, can I breastfeed".
            #"^(?!.*\b(i|we|i've|we've|my (husband|wife|partner)) (have|has|had|got|caught) (a |the )?(\w+ )?colds?\b).*\b(a|another|bad|first|this|caught|get rid of (her|the|a)) cold\b(?! (\w+ )?(bottle|milk|bath|water|hands?|feet|room|air|weather|sore|nights?|days?|washcloth|cloth|food|meal|crib|car|house|snap))|\b(has|having|with|for|from) colds?\b|\bcolds\b"#,
            #"\bcough\w*\b|\b(cold|cough) (medicines?|meds?|syrup|drops)\b|\bsaline\b|\bnose ?frida\b|\bnasal (aspirator|spray)\b|\bsuction (her|his) nose\b|\bhumidifier\b|\bvicks\b|\brobitussin\b|\bmucinex\b"#,
        ],
        "constipation": [
            #"\bconstipat\w*\b|\b(hard|dry|pellets?|pebbles?|rock) (\w+ )?(poops?|poo|stools?)\b|\b(poops?|poo|stools?)\b.{0,20}\b(hard|pellets?|pebbles?|dry|rock)\b|\bblocked up\b|\bprune(s| juice)\b|\b(miralax|laxatives?|glycerin|suppositor(y|ies)|stool softeners?)\b"#,
            #"\b(strain\w*|grunt\w*|push\w*)\b.{0,25}\b(poop\w*|poo|stools?)\b|\b(trouble|hard time|struggl\w*|difficulty|can't|cannot|hurts( her| him)?|pain\w*|afraid|scared|help (her|him))( to)? (poop\w*|pooing|poo)\b"#,
            #"\b(hasn't|has not|hasnt|haven't|not|no|without|doesn't|won't)\b.{0,12}\b(poop\w*|poo|stools?|dirty diapers?|bowel movements?|bm)\b.{0,25}\b(days?|week|weeks|since|yet)\b|\b(days?|week) without (a |any )?(\w+ )?(poop\w*|stool)\b"#,
        ],
        "diaper-rash": [
            #"\b(diaper|nappy|yeast) ?rash\w*\b|\brash\b.{0,25}\b(diaper|nappy|bottom|butt|bum|buttocks|tush\w*)\b|\b(bottom|butt|bum|buttocks|tush\w*|diaper area)\b.{0,25}\b(red|rash|raw|sore|irritated|irritation|bleeding|burn\w*|peeling)\b|\b(red|raw|sore|irritated) (\w+ )?(bottom|butt|bum|buttocks|tush\w*)\b|\b(diaper|rash|zinc|butt|bum) (cream|paste|ointment)\b|\bdesitin\b"#,
        ],
        "cradle-cap": [
            #"\bcradle ?cap\b|\b(scal(y|es)|flak(y|es|ing)|crust(y|s|ed)?|dandruff|greasy|yellow stuff)\b.{0,25}\b(scalp|head|hair|eyebrows)\b|\b(scalp|head|hair)\b.{0,25}\b(scal(y|es)|flak(y|es|ing)|crust(y|s|ed)?|dandruff|greasy)\b"#,
        ],
        "teething": [
            #"\bteeth(e|es|ing|er|ers)\b|\b(teeth|tooth|molars?)\b.{0,20}\b(coming|cutting|hurt\w*|pain\w*|breaking through|erupt\w*)\b|\b(coming|cutting|new|getting)\b.{0,15}\b(tooth|teeth|molars?)\b(?! brush)|\b(sore|swollen|red|itchy|hurting) gums?\b|\bgums?\b.{0,20}\b(hurt\w*|sore|swollen|rub|numb\w*|pain\w*|chew\w*)\b"#,
            #"\borajel\b|\bbenzocaine\b|\bnumbing (gel|cream)\b|\b(amber|teething) (necklace|bead|bracelet|ring|gel|tablet)s?\b"#,
        ],
        "tantrums": [
            #"\btantrums?\b|\bmelt ?downs?\b|\b(throw(s|ing)?|threw) (herself|himself|(a |huge |big )*fits?)\b(?! (off|out|down the|from)\b)|\b(biting|hitting) (reports?|incidents?|phase|habit|stage|problem)\b|\bbiter\b|\b(how|too) strict\b|\bset(ting)? (limits|boundaries)\b|\bmisbehav\w*\b|\bterrible twos\b|\btime[- ]?outs?\b|\b(spank|smack|disciplin|punish)\w*\b"#,
            #"^(?!.*\bmilestones?\b).*\b"# + she + #"( \w+){0,2} (bites|biting|bite|hits|hitting|hit|kicks|kicking|slaps|slapping|scratches|scratching)\b(?! ((her|his|the|a|any|all|on) )?(\w+ )?(head|nails?|tongue|lips?|fingers?|hands?|face|spoons?|floor|wall|ball|balls|milestones?|goals?|targets?|percentile|growth|nipples?|of|into|by|down|toothbrush|brush|cups?|crib|toys?|books?|blankets?|pacifiers?|paci|binky)\b| \d)(?!.{0,30}\b(nurs\w*|breast\w*|latch\w*)\b)"#,
            // Of "bit" only whom: she bites her tongue too, and a dog can bite her.
            "^(?!.*\\b(dog|cat)\\b).*\\b" + she + #"( \w+){0,2} bit (me|us|people|someone|somebody|everyone|(her|his|my|our|another|a|the|the other|some) (\w+ ){0,2}(brother|sister|friends?|teacher|cousin|dad|daddy|mom|mommy|kids?|child|children|boy|girl|baby|toddler|classmate|nanny))\b(?!.{0,30}\b(nurs\w*|breast\w*|latch\w*|nipples?)\b)"#,
            AskToddler.bangsHerHead, AskToddler.toldNo, #"\b(scream|cry|hissy|temper)(ing)? fits?\b"#,
            #"\b(stop|stopping|about|against|with) ("# + her + #" )?(from )?(the )?(biting|hitting|kicking|slapping|scratching)\b(?! (her|his) (nails?|head|lips?|face|skin))(?!.{0,30}\b(nurs\w*|breast\w*|nipples?|latch\w*)\b)"#,
        ],
        "picky-eating": [
            #"\bskip(s|ped|ping)? (her |his )?(breakfast|lunch|dinner|supper)\b|\b(lives|living) on (?!(her|his|my|our|the)\b)"#,
            #"\ball (she|he)('ll| will)?( ever)? (eats?|wants?)( to eat)? (is|are)\b|\b(barely|hardly|didn't|doesn't|won't|hasn't|never) (\w+ )?(eat|eats|ate|eaten|touch|touched|finish|finished) ((any|much|all|some|a bite|of|her|his|the) )*(breakfast|lunch|dinner|supper)\b"#,
            #"\bpicky\b|\bfussy eater\b|\bchoosy eater\b|\b(vegetables|veggies)\b.{0,40}\b(won't|refus\w*|hates?|doesn't|never|spits?|throws?)\b|\b(throw(s|ing)|threw) ((all|whole|her|his|the|of) )*(food|breakfast|dinner|lunch|plate)\b"#,
            #"\b(won't|will not|doesn't|does not|refus\w*|isn't|not|never|hates?|stopped|get (her|him) to|stops)\b.{0,15}\b(eat\w*|tr(y|ies|ying)|want\w*|lik(e|es|ing)|touch\w*|vegetables?|veggies|fruits?|meat)\b.{0,20}\b(vegetables?|veggies|greens|fruits?|meat|protein|new (foods?|things)|foods?|dinner|lunch|meals?|solids|anything (but|except|i (make|cook))|what (i|we) (make|cook)|healthy)\b|\b(hates?|refuses) (all )?(vegetables?|veggies|fruits?|meat|dinner|foods?)\b"#,
            #"\bonly (eats?|wants?|likes?|drinks?|eating|wanting) (to (eat|drink) )?(\w+ ){0,2}(milk|pasta|noodles|bread|nuggets|snacks|carbs|cheese|crackers|sweets|fruit|pouches|junk|same|things|foods?|yogurt|bananas?|fries)\b"#,
        ],
        "potty": [
            #"\bpott(y|ies)\b|\btoilet (train\w*|learn\w*)\b|\b(use|using|sit\w* on|scared of|afraid of) the toilet\b|\bout of diapers\b|\bstop(ping)? (using )?diapers\b|\b(big[- ](kid|girl|boy)|training) (underwear|pants|undies)\b|\bpull[- ]?ups\b"#,
            #"\baccidents? (again|at (daycare|school|night)|in (her|his) (pants|underwear|bed))\b|\b(having|started having|has|had|have) (\w+ )?accidents\b|\bwet(s|ting)? (the|her|his) (bed|pants)\b"#,
        ],
        "diarrhea": [
            // Hers, not "I have diarrhea, can I nurse her".
            #"^(?!.*\b(i|we|i've|we've|my (husband|wife|partner)) (have|has|had|got) (\w+ )?(diarrhea|a (\w+ )?(stomach|tummy|bug|virus))\b).*(\bdiarr?h?o?ea\b|\b(watery|runny|liquid) (\w+ )?(poops?|poo|stools?|diapers?|bowel movements?)\b|\b(poops?|poo|stools?|diapers?)\b.{0,20}\b(watery|runny|liquid|like water)\b|\b(stomach|tummy) (bug|flu|virus)\b|\b(rota|noro)virus\b(?! (vaccin\w*|shots?|drops|doses?)))"#,
            #"^(?!.*\b(had|drank|took|gave|given)\b.*\bat \d).*(\bpedialyte\b|\brehydrat\w*\b|\belectrolytes?\b)"#,
        ],
        "temperature": [
            // How to take it, not what it was: that has the Guide's limits. Nor that of a bath or a bottle.
            #"^(?!.*\b(bath\w*|water|milk|bottle|formula|room|nursery|oven|food|outside|weather|batter(y|ies)|mercury|broke\w*|swallow\w*)\b)(?!.*\b(9\d|1[01]\d|3[5-9]|4[0-2])(\.\d)?\b).*(\b(take|taking|check|checking|measure|measuring|get|getting)\b.{0,25}\b(temps?|temperature)\b|\bthermometers?\b|\b(temps?|temperature)\b.{0,30}\b(rectal\w*|bottom|armpit|under (the|her|his) arm|in (the|her|his) (ear|mouth)|forehead)\b|\brectal temp\w*\b)"#,
        ],
        "pacifier": [
            #"\bpacifiers?\b|\bpac(i|y)(s|es)?\b|\bbink(y|ies|ie)\b|\bdumm(y|ies)\b|\bsoothers?\b|\bthumb[- ]?suck\w*\b"#,
            // Her fist and fingers are how she says she is hungry.
            #"^(?!.*\bhungry\b).*(\bsuck\w*\b.{0,15}\bthumbs?\b|\bthumbs?\b.{0,20}\bsuck\w*\b)"#,
        ],
        "eyes": [
            // Not one with something in it, or yellow: those have their own.
            #"^(?!.*\b(bleach|cleaners?|detergent|soap|shampoo|chemicals?|spray\w*|sanitizer|sunscreen|sand|perfume|glue|pok(e|ed|ing)|scratch\w*|hit|whites|jaundice)\b).*(\b(eyes?|eyelids?|eyelashes)\b.{0,30}\b(goop\w*|goo|gooey|gunk\w*|crust\w*|discharge|pus|sticky|stuck|glued|red|pink|puffy|swollen|watery|water(s|ing)|runny|teary|leak\w*|drain\w*|ooz\w*)\b|\b(goop\w*|goo|gooey|gunk\w*|crust\w*|discharge|pus|sticky|red|pink|puffy|swollen|watery|runny)\b.{0,25}\b(eyes?|eyelids?)\b)"#,
            #"\bpink ?eye\b|\bconjunctivitis\b|\btear ducts?\b"#,
        ],
        "thrush": [
            #"\bthrush\b|\bwhite (\w+ )?(patch\w*|spots?|stuff|coating|film|tongue)\b.{0,25}\b(mouth|tongue|cheeks?)\b|\b(mouth|tongue|cheeks)\b.{0,20}\b(white|milky)\b(?! teeth)|\bwhite (tongue|mouth)\b|\byeast\b.{0,20}\b(mouth|tongue)\b"#,
        ],
        "flat-head": [
            #"\bflat\w*\b.{0,30}\bhead\b|\bhead\b.{0,25}\b(flat\w*|lopsided|misshap\w*|uneven|asymmetric\w*|(funny|weird|odd|normal) shape|shape)\b|\bflat spots?\b|\bplagiocephaly\b|^(?!.*\b(bikes?|biking|bicycle|scooter|trike|tricycle|skat\w*|ski\w*|ride|riding)\b).*\bhelmets?\b|\bsoft ?spots?\b|\bfontanel\w*\b"#,
        ],
        "separation": [
            #"\bseparation (anxiety|issues)\b|\b(stranger anxiety|strangers?)\b.{0,25}\b(cr(y|ies|ying)|afraid|scared|shy|normal)\b|\b(afraid|scared|shy|cr(y|ies|ying)) (of|around|with|at|near) (strangers|new people|other people|everyone|people)\b|\bcling(y|s|ing)\b|\bdrop[- ]?offs?\b"#,
            #"\b(cr(y|ies|ying)|scream(s|ing)?)\b.{0,25}\b(when|whenever|every time|if|as soon as|once|after|because) (i|we|mom\w*|mum\w*|dad\w*|my (husband|wife|partner)|(her|his) (mom|mum|dad)) (\w+ )?(leave|leaves|left|go|goes|walk|walks|step|steps|disappear|disappears|am gone|is gone)\b(?! (her|him|the baby) (in|to))|\b(leave|leaves|leaving)\b.{0,20}\b(daycare|with (the|a) (sitter|babysitter|nanny))\b.{0,20}\bcr(y|ies|ying)\b|\b(daycare|preschool)\b.{0,25}\bcr(y|ies|ying)\b|\bcr(y|ies|ying)\b.{0,25}\b(at|to) (daycare|preschool)\b"#,
        ],
        "visitors": [
            #"\bvisitors?\b|\b(people|family|friends?|relatives|guests?|company|grandparents?|grandma|grandpa|in-laws|parents|everyone|someone|somebody|siblings?|cousins?) (\w+ )?(visit\w*|come over|coming over|meet\w*|hold\w*|be around)\b.{0,12}\b(her|him|us|(the |my |our )?(baby|newborn))\b"#,
            #"\bwash\w* (their|his|her) hands\b.{0,25}\b(hold\w*|touch\w*|visit\w*)\b|\b(who|people|everyone|family) (\w+ )?(needs?|gets?|should get|to get) (\w+ ){0,3}(tdap|whooping cough|flu) (shot|vaccine)\b|\bcocoon\w*\b"#,
        ],
        "night-terrors": [
            #"\bnight ?terrors?\b|\bsleep terrors?\b|\bnightmares?\b|\bbad dreams?\b"#,
            #"^(?!.*\b(naps?|bed ?time|bath\w*|teeth|dinner|(put|putting|lay|laying) (her|him))\b).*\b(scream|shriek|yell|thrash)\w*\b.{0,40}\b(in the (middle of the )?night|at night|every night|in (her|his) sleep|without waking|(still |fast |sound )?asleep|sleeping)\b|\bcr(y|ies|ying)\b.{0,30}\b(in (her|his) sleep|without waking|still (asleep|sleeping))\b"#,
            #"^(?!.*\bnaps?\b).*\b(wakes?|woke|waking) (up )?(\w+ )?(screaming|shrieking|terrified|panicked|panicking|hysterical|in a panic)\b|^(?=.*\b(night|sleep\w*|asleep|wak(es|ing)|woke)\b).*\b(doesn't|does not|didn't) (\w+ )?(know (who i am|me|us|who we are|where she is)|recogni[sz]e (me|us|anyone))\b"#,
        ],
        "toothbrushing": [
            fightsIt + #".{0,40}\b(brush\w*\b.{0,15}\b(teeth|tooth)|(teeth|tooth)\b.{0,10}\bbrush\w*)\b"#,
            #"\bbrush\w*\b.{0,15}\b(teeth|tooth)\b.{0,40}"# + fightsIt,
            fightsIt + #".{0,20}\btooth ?brush\w*\b|\btooth ?brush\w*\b.{0,25}"# + fightsIt,
        ],
        "daycare-cold": [
            going + #".{0,30}"# + daycare + #".{0,40}"# + unwell,
            unwell + #".{0,40}"# + going + #".{0,30}"# + daycare,
            #"(?<!\bfrom )"# + daycare + #" (\w+ )?(with|if|when|while)\b.{0,20}"# + unwell,
            #"\b(keep(ing)?|stay(ing)?|leave) ((her|him) )?home\b.{0,30}"# + unwell,
        ],
        "drinks": [
            #"^(?!.*\b(constipat\w*|poop\w*|diarrh\w*|spill\w*|spilt|stain\w*|rash)\b).*\bjuices?\b"#,
            notMine + #"^(?!.*\b(bath\w*|pool|swim\w*|formula|mix\w*|boil\w*|warm|temp\w*|hose|splash\w*|sink|ears?|nose|eyes?|tub|lake|beach|swallow\w*|diarrh\w*|constipat\w*|play\w*|table|toilet|scared|afraid)\b).*\b(how much|enough|more|needs?|drinks?|drinking|give|offer|have|only|just|like) (\w+ ){0,4}water\b"#,
            #"\bwhat\b.{0,15}\b(can|should|could|may|does) (she|he|a toddler|toddlers|my \w+) (\w+ )?drink\b"#,
            notMine + #".*(\b(chocolate|flavou?red|strawberry) milk\b|\b(soda|lemonade|kool-?aid|gatorade|sports drinks?|capri suns?)\b|\b(can|could|may|should|ok|okay|safe) .{0,20}\b(have|drink|give (her|him)) (\w+ ){0,3}(tea|coffee)\b)"#,
        ],
    ]
}
