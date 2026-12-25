import Foundation

/// Which of the Guide's emergencies a question is about. Their lines are shown
/// above any answer, whether or not a model gives one. A card with a number on it for
/// "she fell asleep at 7" would soon go unread, so a word with an everyday use
/// needs a second one beside it. What they miss that may still mean she's hurt or
/// ill gets `AskSafety.ifWorried`.
enum AskEmergencies {
    /// The signs of illness in a newborn are only for her first month: "she sleeps
    /// a lot today" is one then, and later just a nice day.
    static func topics(for question: String, ageDays: Int?, in region: HelpRegion) -> [Emergencies.Topic] {
        let asked = AskWords.aboutHer(question), isNewborn = Emergencies.isFirstMonth(ageDays: ageDays)
        let found = Emergencies.topics.compactMap { topic -> Emergencies.Topic? in
            guard let signs = byLine[topic.id] else {
                let patterns = (byTopic[topic.id] ?? []) + (isNewborn ? [] : afterTheFirstMonth[topic.id] ?? [])
                return patterns.contains { AskPatterns.matches($0, in: asked) } ? topic : nil
            }
            guard isNewborn || topic.id != "newborn" else { return nil }
            let found = signs.filter { AskPatterns.matches($0.asked, in: asked) }
            guard !found.isEmpty else { return nil }
            // What is a reason to call 911 stays, unless the reasons have nothing to do with each other.
            return topic.showing(keeping911: topic.id != "other") { line in found.contains { AskPatterns.matches($0.line, in: line.text) } }
        }
        return withoutRepeats(found).map { $0.written(for: region) }
    }

    /// A bite that bleeds is in two topics with the same line. Once is enough, and it stays with the rest about the bite.
    private static func withoutRepeats(_ topics: [Emergencies.Topic]) -> [Emergencies.Topic] {
        let said = topics.filter { $0.id != "other" }.flatMap(\.lines).map(\.text)
        return topics.compactMap { topic -> Emergencies.Topic? in
            guard topic.id == "other" else { return topic }
            let rest = topic.showing(keeping911: false) { !said.contains($0.text) }
            return rest.groups.isEmpty ? nil : rest
        }
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] {
        (Array(byTopic.values) + Array(afterTheFirstMonth.values)).flatMap { $0 } + byLine.values.flatMap { $0 }.flatMap { [$0.asked, $0.line] }
    }

    private static let color = #"(blue|blueish|bluish|gr[ae]y(ish)?|purple|purplish)"#
    /// Her lips or face, or all of her. "She looks blue", but not what she has on.
    static let blueOrGray = [
        #"\b(lips?|face|skin|mouth|tongue)\b.{0,20}\b"# + color + #"\b|\b"# + color + #"\b.{0,12}\b(lips?|face|skin|mouth|tongue)\b"#,
        #"\b"# + color + #"( (tinge|tint|ring|colou?r|shade))? (around|round|near|on|in) (\w+ ){0,3}(lips?|mouth|nose|face|tongue)\b"#,
        #"(?<!\b(poop|poo|stools?|diapers?|eyes?|hair|hands?|feet|foot|arms?|legs?|fingers?|toes?)\b.{0,20})\b(turn(s|ed|ing)?|went|goes|going|gone|looks?|looking|looked|she's|she is|he's|he is|baby is) ((a (bit|little)|very|really|kind of|kinda|slightly|all|so|almost|completely|totally) )?"# + color + #"\b(?! (toy|ball|block|book|cup|blanket|shirt|dress|hat|onesie|outfit)s?\b)"#,
    ]
    /// Asleep, behind, off the breast, off her curve: she is fine.
    private static let notAFall = #"(?! ((back|right|fast|straight|sound) )?(asleep|to sleep|behind|ill|in love|short|within|(below|under) (the )?(average|\d+)|apart|to \d+|from \d+|out(?! of)|out of (her|his) mouth|off (the |my |her |his )?(\w+ )?(breast|boob|nipple|latch|bottle|curve|chart))\b)"#
    /// "I fell asleep with her on the couch", when that is all of it: whatever comes after it may be a fall.
    private static let dozedOff = #" asleep (with|holding|nursing|feeding) (her|him|((the|my|our) )?baby)( (in|on) (my|her|his|the|our|a) (\w+ )?(couch|sofa|settee|(arm ?|rocking )?chair|recliner|rocker|glider|bed|chest|lap|arms))?( (again|last night|tonight|today|yesterday|this morning))*(\W+(is|was) (that|it|this) (\w+ )?(ok|okay|safe|bad|dangerous|risky))?\W*$"#
    /// "How long can she go without eating", when that is all of it: about the next feed, not one she refused.
    private static let howLongBetweenFeeds = #"\W*how long (can|should|could|may) (she|he|babies|newborns|(a|the|my|our) (\w+ )?(baby|newborn)) (go|last|sleep|be) without (eating|feeding|nursing|food|milk|(a |any )?(feed|bottle))( (at night|for|overnight))?\W*$"#
    /// Not her own head, a rattle or a bottle. What it can do to her is the same as after a fall, and "Questions parents ask" says to have her seen today even if she seems well.
    static let shaken = #"^(?!.*\b(asleep|sleeping)\b.*\bshook\b)(?!.*\bshook (her|him) (to wake|awake|and nothing)\b).*(\b(shook|shaken) (her|him|(the|my|our|a) (baby|newborn|daughter|son|child))\b(?! (?!(when|because|cause|to|and|or|so|hard|harder|really|an?|by|once|twice|too|very|pretty|quite|for|out|last|today|yesterday|tonight|this|while|in|at|on|with|gently|lightly|roughly|violently|badly|earlier|just|but|yet|though|although|then|before|after|until|again|about|almost|maybe|now|she|he|i|we|is|was|should|what|how|will|could|can|did|does|do|\d+)\b)\w)|\b(she|he|baby) (was|got|has been|had been|might have been|may have been) (\w+ )?shaken\b(?! (up|by the)\b)|\b(been|was|got) shaken (hard|by (a|the|my|her|his))\b)"#

    private static let swallowed = #"\b(swallow\w*|ate|eaten|eating|ingest\w*|chew\w*|lick\w*|drank|drinking|bit(ten)? (into|on|off|through|an?|the|some|my)|nibbl\w*|suck(ed|ing)( on)?|sipp?(ed|ing)|tast(ed|ing)|munch\w*|got (into|(a )?hold of)|(mouthful|handful) of|(in|into|up|down) (her|his) (mouth|nose|ear|ears|throat)|stuck)\b"#
    private static let household = #"\b(bleach|ammonia|detergent|laundry (pod|pac|soap|capsule|packet)s?|(dishwasher|laundry) (pod|tablet|soap|capsule|powder|liquid|gel|salt)s?|washing (up liquid|powder|capsules?|tablets?|pods?|liquid)|dish (soap|liquid)|fabric softener|(bathroom|kitchen|oven|toilet|cleaning|bug|insect|hair) spray|hair dye|hand gel|essential oils?|fertili[sz]er|rat poison|chlorine|e-?liquid|weed (gumm\w+|brownie|cookie)|gummies|deodorant|pods?|cleaners?|cleaning (product|fluid|spray|solution|stuff)s?|disinfect\w*|sanitizer|antifreeze|gasoline|petrol|kerosene|lamp oil|pesticides?|insecticide|weed ?killer|paint thinner|nail polish|perfume|mouthwash|windex|lysol|clorox|rubbing alcohol|vape|nicotine|cigarettes?|cannabis|marijuana|edibles?|pills?|wild mushrooms?|house ?plants?|soap|shampoo|toothpaste|lotion|sunscreen|(diaper|nappy|rash|zinc|butt|bum) (cream|paste|ointment)|desitin|glue|paint|crayons?)\b"#
    private static let medicine = #"(medicines?|medications?|meds|tylenol|acetaminophen|paracetamol|calpol|ibuprofen|motrin|advil|benadryl|melatonin|drops|vitamins?|iron|syrup|calprofen|nurofen|aspirin|dayquil|nyquil|sudafed|zyrtec|claritin|antihistamine|antibiotics?|amoxicillin|painkillers?|birth control)"#
    /// Ones no parent gives as food or a daily drop, so "she drank the Tylenol" is enough.
    private static let strong = #"(medicines?|medications?|tylenol|acetaminophen|paracetamol|calpol|ibuprofen|motrin|advil|benadryl|melatonin|cough syrup|calprofen|nurofen|aspirin|dayquil|nyquil|sudafed|zyrtec|claritin|antihistamine|painkillers?|birth control)"#
    private static let object = #"\b(coins?|penny|nickel|dime|quarter(?! of)|buttons?|beads?|toys?|marbles?|legos?|pins?|needle|screws?|nails?|staples?|earrings?|ring|jewelry|paper ?clips?|glass(?! of)|plastic|rocks?|pebbles?|stones?|balloon)\b"#

    /// Small enough to swallow, so in her mouth is enough. Toys are in there all day.
    private static let smallThing = #"\b(coins?|penny|nickel|dime|buttons?|beads?|marbles?|pins?|needle|screws?|nails?|staples?|earrings?|paper ?clips?|glass|pebbles?|stones?|balloon|magnets?|gravel)\b"#
    private static let food = #"\b(food|milk|formula|air|water|spit|drool|mucus|phlegm|snot|bite|spoon(ful)?|puree|cereal|banana|apple|bread|toast|egg|rice|pasta|cheese|yogurt|meat|chicken|fruit|veg\w*|peas?|carrots?|bean|lunch|dinner|breakfast|medicine|tylenol|dose|drops|vitamins?|blood|amniotic|meconium)\b"#

    /// Not soap, shampoo or lotion: the AAP calls those harmless to the eye.
    private static let chemical = #"\b(bleach|ammonia|detergent|laundry (pod|pac)s?|dishwasher (pod|tablet)s?|cleaners?|cleaning (product|fluid|spray|solution|stuff)s?|disinfect\w*|antifreeze|gasoline|petrol|kerosene|lamp oil|pesticides?|insecticide|weed ?killer|paint thinner|nail polish remover|(super|nail|gorilla|krazy) ?glue|(washing|laundry|dishwasher|bleaching|cleaning|chlorine) (powder|liquid|capsules?|tablets?)|(bathroom|kitchen|oven|toilet|cleaning) spray|chlorine|hair dye|battery acid|fertili[sz]er|chemicals?|drano|lye|acid|poison|windex|lysol|clorox|pine-?sol)\b"#
    private static let limbs = #"\b(hands?|feet|foot|arms?|legs?|fingers?|toes?|(finger|toe)? ?nails?)\b"#
    private static let reacting = #"\b(rash|hives|welts?|swell\w*|swoll\w*|puffy|itch\w*|wheez\w*|(red|blotchy|raised) (\w+ )?(spots?|patch\w*|dots|bumps|marks|blotches|welts|skin)|covered in (red|spots|bumps|dots)|blotch(es|y)|broke out|breaking out)\b"#
    private static let allergen = #"\b(peanuts?|nuts?|almonds?|cashews?|walnuts?|pecans?|pistachios?|hazelnuts?|sesame|tahini|hummus|eggs?|fish|salmon|tuna|cod|shrimps?|prawns?|shellfish|crab|lobster)\b"#
    private static let justAte = #"(\b(after|from|since) (\w+ ){0,3}(eat\w*|try\w*|having|food|formula|bottle|milk|dairy|yogurt|cheese|wheat|soy|cereal|strawberr(y|ies)|antibiotics?|amoxicillin|medicine|penicillin)\b|\b(tried|trying|ate|had|gave|introduced|given|after|from|new)\b.{0,30}"# + allergen + #"|\bfirst time\b.{0,30}\b(eating|trying|food|cereal|milk|formula|yogurt)|\b(tried|gave|had|ate)\b.{0,40}\bfirst time\b)"#
    private static let limbColor = limbs + #"( \w+){0,3} "# + color + #"\b(?! (socks?|shoes?|booties|mittens?|gloves|pants|blanket|toy))|\b"# + color + #" "# + limbs
    private static let vomits = #"\b(vomit\w*|threw up|throw(s|ing|n)? up|puk(e|ed|es|ing))\b"#

    private static let animal = #"(?<!\b(hot|corn|stuffed|toy|plush) )\b(dogs?|doggy|doggie|pupp(y|ies)|cats?|kitt(y|en|ens|ies)|animals?(?! crackers?)|pets?|raccoons?|squirrels?|chipmunks?|bats?|rats?|mouse|mice|hamsters?|gerbils?|guinea pigs?|rabbits?|bunny|ferrets?|fox|coyotes?|skunks?|monkeys?|horses?|pony|goats?|pigs?|parrots?)\b"#
    /// What a dog chews all day, and nobody was bitten.
    private static let aThing = #"((her|his|the|a|our|my) )?(\w+ )?(toys?|teddy|bear|doll|blanket|bottles?|shoes?|socks?|slippers?|diapers?|pacifier|paci|binky|books?|balls?|stroller|crib|couch|sofa|chair|carpet|rug|furniture|door|food|snacks?|sandwich|bone|treats?|leash|mailman|vet|neighbou?r|cat|dog|puppy|kitten)\b"#
    /// One of hers, not a chair's: "she doesn't put weight on her legs yet" is about learning to stand.
    private static let limb = #"(?<!\b(my|chair|table|crib|doll|doll's|toy|bed|teddy|teddy's|bear's) )\b(leg|foot|ankle|knee|hip|arm|elbow|wrist|shoulder)\b(?! of (the|a|her|his)\b)"#
    private static let wont = #"\b(won't|will not|can't|cannot|couldn't|wouldn't|refus(es|ed|ing)( to)?|unable to|not able to|not|isn't|doesn't( want to)?|didn't|stopped|barely|hardly|no longer|afraid to|scared to)"#
    private static let fromAShotOrASting = #"^(?!.*\b(shots?|vaccin\w*|sting|stung|bites?|bitten|bee)\b).*"#
    private static let fingers = #"\b(her |his |the )?(\w+ )?(fingers?|fingertips?|thumb|pinky|pinkie|hand|toes?)\b"#
    private static let slammed = #"\b(slam\w*|smash\w*|crush\w*|squash\w*|squish\w*|pinch\w*|jammed|trapped)\b"#
    private static let shut = #"\b(slam\w*|smash\w*|crush\w*|squash\w*|squish\w*|pinch\w*|jammed|trapped|shut|caught|stuck|closed)\b"#
    private static let door = #"\b(doors?|drawers?|gate|hinges?|windows?|cabinet|cupboard|closet|trunk|lid|elevator|stroller)\b"#
    /// "How do I keep her fingers from getting caught in the door."
    private static let notToPreventIt = #"^(?!.*\b(prevent\w*|avoid|keep (her|his)|protect|guards?|stop (her|his|him|them))\b).*"#
    private static let intoHerNose = #"\b(up|in|into|inside|down) (her|his|the baby's) (\w+ )?(nose|nostrils?|ears?|ear ?canal|ear ?hole)\b"#
    /// Small enough for there. What is meant to go in, and what is in there anyway, isn't among them.
    private static let smallEnough = #"\b(beads?|peas?|chickpeas?|lentils?|beans?|corn|popcorn|kernel|rice|seeds?|nuts?|peanuts?|raisins?|berry|blueberry|grape|cheerios?|macaroni|crumbs?|candy|m&ms?|skittles?|legos?|toys?|buttons?|coins?|penny|dime|marbles?|magnets?|earrings?|stickers?|crayons?|erasers?|foam|sponge|styrofoam|paper|tissue|cotton(?! ball)|pom ?poms?|play ?-?doh|putty|slime|clay|pebbles?|stones?|a rock|gravel|a stick|twig|grass|a leaf|bugs?|insect|a fly|ant|screws?|pins?|glitter|(?<!\b(whisper|whispered|sing|sang|say|said) )something|(foreign )?objects?|foreign body|a (\w+ )?thing)\b"#
    private static let meantForThere = #"(?<!\b(batter(y|ies)|thermometer|drops|saline|aspirator|nose ?frida|frida|sucker|suction|syringe|bulb|q-?tips?|swabs?|spray|tube|wax|earwax|boogers?|snot|mucus|congestion|water|milk|wind|fingers?|thumb|pinky|hands?|tongue)\b.{0,45})"#
    /// Small enough for her eye, and no cleaner: that is under poison.
    private static let speck = #"\b(something|sand|dirt|dust|glitter|grit|mulch|saw ?dust|gravel|glass|metal|splinter|speck|fleck|crumbs?|food|lemon( juice)?|pepper|eyelash|lash|bug|fly|gnat|insect|(piece|bit|chip|grain)s? of \w+)\b(?! (spray|cleaner|polish|repellent|wrong|different|special)\b)"#

    /// Long lists: what was asked, and words of the lines that are about it.
    private static let byLine: [String: [(asked: String, line: String)]] = [
        "newborn": [
            (#"^(?!.*\b(poop|poo|stools?|diaper|latch|cord|stump|number|chart|log|app|swaddle)\b).*\b(doesn't|does not|not|isn't) (\w+ )?(look|looking|seem|seeming|act|acting) (\w+ )?right\b|\bnot (herself|himself)\b|\bsomething('s| is) (really |very )?(wrong|off)\b|^(?!.*\b(poop|poo|stools?|diaper|rash|cord|stump)\b).*\b(acting|looks?|looking|seems?) (really |very |so |a (bit|little) )?(weird|strange|odd|funny|off|different(ly)?|wrong|abnormal)\b(?! (from|every|than (her|his|my)))|\bout of it\b|\b(quieter|calmer) than (usual|normal|before)\b"#, "looks or acts changes"),
            (#"\bmoan\w*|^(?!.*\b(poop\w*|poo|push\w*|strain\w*|gas|gassy|stretch\w*)\b).*\bgrunt\w*"#, "moan or grunt"),
            (#"^(?!.*\b(neck|head|supply|suck\w*|latch\w*|cry)\b).*\b(very|so|really|too|seems|looks|feels|is|she's|he's) (\w+ )?weak\b"#, "very weak"),
            (#"\b(vomit\w*|spit\w*|threw|throw\w*|puk\w*)\b.{0,20}\b(green|bile)\b|\b(green|bile)\b.{0,10}\b(vomit\w*|spit\w*|puke)\b|\bgreen\b.{0,25}\b(her|his) mouth\b|\bbilious\b"#, "vomit is green"),
            (#"\b(limp|floppy)\b(?! (hat|bunny|ears?))|\bmov(es|ing) (much |a lot |way )?less\b|\b(hasn't|has not|barely|hardly) (\w+ )?moved\b|\b(not|isn't|isnt|barely|hardly) moving (as |very |that |so )?much\b|\bless (active|movement)\b|\b(hardly|barely) mov(es|ed)\b|\b(doesn't|doesnt|isn't|isnt|not) (\w+ )?mov(e|ing) (\w+ )?(much|a lot)\b(?! at night)|\bstopped (kicking|moving)\b|\brag ?doll\b|\b(no|low|poor) (muscle )?tone\b"#, "floppy"),
            (#"\b(weak|poor|bad)(ly)?\b.{0,12}\b(suck\w*|latch)\b|\b(suck\w*|latch)\b.{0,15}\b(weak\w*|poor(ly)?)\b|\b(can't|cant|cannot|won't|wont|not|isn't|isnt|doesn't|doesnt|stopp\w*|barely|hardly) (\w+ )?suck(s|ing)?\b(?! (\w+ ){0,3}(thumb|hands?|fingers?|fist|pacifier|paci|binky)\b)"#, "suck"),
            (#"\b(weak|strange|weird|odd|different|unusual|high[- ]pitched)( \w+)? cr(y|ies|ying)\b(?!.*\bhungry\b)|\bcr(y|ies|ying)\b.{0,20}\b(weak\w*|strange\w*|weird\w*|odd|different\w*|changed|high[- ]pitched|hoarse|faint|very quiet|quieter)\b"#, "cry has changed"),
            (#"\bcough\w*|\bdiarrh?o?ea\b|"# + vomits + #"|\b(she|he|baby)('s| is| looks| seems| got| gets| may be| might be)? (\w+ )?(sick(?! of)|ill|unwell)\b|^(?!.*\b(i|i've|we|we've) (\w+ )?(have|had|got|caught)\b).*\b(has|have|had|got|caught|getting|with) (a |the |my |our |his |her (brother|sister)'s )(\w+ )?(cold|flu|virus|infection)\b|\brunny nose\b|\bunder the weather\b|\bhas the runs\b"#, "sign of illness"),
            (#"\b(won't|wont|not|doesn't|doesnt|have to|has to|having to|need to|needs to|hard to) (keep )?(be )?(wake|waking|woken|rouse)\b(?=.{0,15}\b(eat|feed\w*|nurse|bottles?|milk)\b)(?<!\b(do|should|if|when) (i|we) .{0,15})"#, "feeding has changed"),
            ("^(?!" + howLongBetweenFeeds + #")[\s\S]*?(?:"# + AskSafety.notEating + ")", "feeding has changed"),
            (#"\b(not|isn't|isnt|doesn't|doesnt|hasn't|hasnt|barely|hardly) (\w+ )?(feed(ing)?|fed|nurs(e|ing|ed)|eat(ing)?) (\w+ )?(well|much|properly)\b|\b(eat|eats|eating|ate|feeds|feeding|nurses|nursing|drinks|drinking|drank|takes|taking|took) (much |a lot |way |a bit |a little )?less\b|\bpoor (feeding|feeder|appetite)\b|\b(feeds|feeding|eats|eating) poorly\b"#, "feeding has changed"),
            (#"^(?!.*\b(save|saved|reuse|keep|store|fridge|leftover)\b).*\b(not|can't|cant|won't|wont|doesn't|doesnt|isn't|isnt|didn't|didnt|never) (\w+ )?finish(ing|es|ed)?\b.{0,20}\b(feed\w*|bottles?|milk|eating)\b"#, "feeding has changed"),
            (#"\bsweat\w*\b.{0,25}\b(feed\w*|eat\w*|nurs\w*|bottles?|breast\w*)\b|\b(feed\w*|eat\w*|nurs\w*|bottles?|breast\w*)\b.{0,20}\bsweat"#, "sweats"),
            (#"^(?!.*((\bnot|n't|\bnever) (\w+ )?sle(ep|pt)|\bon (me|us)\b|\bwhat time\b)).*\bsle(ep|eps|eping|pt)\b.{0,12}\b(a lot|so much|too much|(more|longer) than (usual|normal|before)|(so |much |a lot |way )more|all day|all the time|non-?stop|constantly|(18|19|2[0-4]) hours)\b(?! (better|less|longer|at night))|\basleep (all|most of the) day\b|\b(only|just) wants to sleep\b|\ball (she|he) does is sleep\b"#, "sleeps more"),
            (#"\b(sleepier|drowsy)\b|^(?!.*\b(i'm|im|i am|we're|we are|me)\b).*\b(very|so|too|really|extra|unusually) (sleepy|tired)\b|\b(won't|wont|can't|cant|doesn't|doesnt|not|hard to) (\w+ )?stay(ing)? awake\b|\b(can't|cant|cannot|couldn't|hard to) keep (her|him|the baby|my baby) awake\b|\b(barely|hardly) wak(es|ing|ed)\b|\bwoke(n)? up less\b|\b(doesn't|doesnt|didn't|didnt) want to wake\b"#, "sleeps more"),
            (limbColor + #"|^(?!.*\b(poop|poo|stools?|diaper|pee|urine)\b).*\b(pale|mottled|marbled|white as|(lost|has no) (her |his |any )?colou?r)\b"#, "arms or legs"),
            (#"\b(soft spot|fontanel\w*)\b.{0,20}\b(swell\w*|swoll\w*|bulg\w*|puff\w*|raised|sticking|sticks|hard|tense)\b|\b(swollen|bulging|puffy|raised|hard|bulge|bump|lump|swelling)( (on|in|over|at) (her|his|the))? (soft spot|fontanel)"#, "soft spot"),
            (AskSafety.fever, "has a fever"),
            (#"\b(low|below|under(?! (arm|(her|his|the|an) (\w+ )?arm))|dropp\w*|fell|falling)\b.{0,15}\btemp(s|erature)?\b(?! (outside|in (the|her)))|\btemp(s|erature)?\b.{0,20}\b(low|below|under(?! (arm|(her|his|the|an) (\w+ )?arm))|dropp\w*|fell|falling|3[0-5]([.,]\d+)?|9[0-5]([.,]\d+)?|96([.,][0-7])?)\b|\b(9[0-5]([.,]\d+)?|96([.,][0-7])?) ?(°|f\b|degrees)|\b3[0-5]([.,]\d+)? ?(°|c\b|degrees)|\btemp(s|erature)?\b.{0,15}\b(won't|wont|not|doesn't|doesnt|isn't|isnt) (com(e|ing)|go(ing)?) up\b|^(?!.*\b(hands?|feet|foot|fingers?|toes?|nose)\b).*(\b(she|he|baby|body|chest|tummy|skin) (feels|is) (\w+ )?cold\b(?! (at night|in here|in the))|\bcold to the touch\b)"#, "temperature is below"),
        ],
        "contact": [
            (#"("# + chemical + #"|\b(hand gel|sanitizer|rubbing alcohol|perfume|deodorant|air freshener|(bug|insect|hair|sun ?(screen|block)) spray|spray(-on| on)? sun ?(screen|block)|glue)\b).{0,30}\b(in|into|near|on) ([\w']+ ){0,3}eyes?\b|"# + chemical + #".{0,30}\b(in|into|near) (her|his|the) (\w+ )?face\b|\b(bug|insect|hair|sun ?(screen|block)) spray\b.{0,20}\b(in|into|on|all over) (her|his) (\w+ )?face\b|\beyes?\b.{0,30}("# + chemical + #"|\b(hand gel|sanitizer|rubbing alcohol|perfume)\b)"#, "eyelid"),
            (chemical + #".{0,30}\b(on|onto|over) ((her|his) (\w+ )?(skin|hands?|arms?|legs?|face|feet|foot|body|tummy|belly|stomach|back|head|hair|neck|chest|fingers?)\b|(her|him|herself|himself)\b(?=$|[.,!?;]| (and|by|while|when|just|this|today)\b))|\b(skin|hands?|arms?|legs?|face)\b.{0,20}\b(touched|covered in|splashed)\b.{0,15}"# + chemical + #"|\b(she|he|baby)( \w+)? touched\b.{0,12}"# + chemical, "clothes"),
            (#"\bfumes\b|\bgas leak\b|\bgas smell\b|\bsmells? (of )?gas\b|\bcarbon monoxide\b|\bmix\w*\b.{0,15}\b(bleach|ammonia)\b|\b(breath\w*|inhal\w*|sniff\w*)\b.{0,20}"# + chemical, "fumes"),
        ],
        "other": [
            (#"^(?!.*(\b(i'm|i am|am i|i)( still| always| only)? bleed|\b(postpartum|lochia|a little|a bit|slightly|spotting|nipples?|pregnan\w*|period)\b)).*(?<!\bnose ?)\bbleed(s|ing)?\b|\bnose ?bleeds?\b.{0,30}\b(min|minutes?|hours?|won't|not stop\w*|still|keeps)\b|\bstill (bleeding|coming out|oozing|gushing|pouring)\b|(\bbled|bleed\w*|\bblood)\b.{0,25}\b(won't|wont|doesn't|doesnt|can't|cant|not) (\w+ )?stop|\bstop the bleeding\b|\bgushing\b|\b(cut|sliced|nicked|split) (\w+ ){0,5}(her|his|the baby's|baby's|my baby's|my \w+'s|dd's|ds's?|dds|babys) (\w+ )?(fingers?|toes?|thumb|skin|hand|foot|lip|ear|head|face|chin|leg|arm|knee|tongue)\b(?! ?nails?)|\bdeep cut\b|\bblood everywhere\b|\blosing (\w+ ){0,4}blood\b"#, "bleeding"),
            (#"\ballergic reactions?\b|\banaphyla\w*|\bepi-?pen\b|\bhives\b|\b(lips?|tongue|face|throat|mouth)\b.{0,15}\b(swell\w*|swoll\w*|puff\w*)\b|\b(swollen|puffy|swelling) (\w+ ){0,2}(lips?|tongue|face|throat)\b"#, "allergic"),
            // Her skin, her breath or her stomach, soon after something she ate, was given or was stung by.
            (#"^(?!.*\b(diaper|nappy|bum|butt|bottom)\b)(?=.*"# + reacting + #")(?=.*("# + justAte + #"|\bstung\b|\b(bee|wasp|hornet) sting\b))"#, "allergic"),
            (#"^(?=.*(\bwheez|"# + vomits + #"|\bcoughing\b))(?=.*\b(after|had|ate|tried|trying|gave|given|eating|from)\b.{0,30}"# + allergen + #")"#, "allergic"),
            (#"\b(could|might|may|is) (this|it|that|these) (\w+ ){0,2}(be |from )?((a|an|the) )?(\w+ )?(allergy|allergies|allergic)\b|(?<!\bno )\breact(ion|ed|ing|s)? (badly )?(to|after|from)\b(?!.{0,20}\b(songs?|music|toys?|books?|dog|cat|voice|name|lemon|vaccines?|shots?|news)\b)"#, "allergic"),
            (#"\bsubmerged?\b|\b(inhal\w*|aspirat\w*|breathed in|chok\w* on|cough\w* up|swallowed (a )?(lot|lots|ton|bunch|load|mouthful)s? of) (\w+ ){0,2}water\b|\bfell in(to)? (the |a |his |her )?(\w+ )?(toilet|bath\w*|tub|bucket|sink|fountain|ditch)\b|\b(face|head) ((is|was|went|fell|slipped|got|stayed|ended up|all) ){1,2}(in|under) (the )?(bath ?|pool ?)?water\b|^(?!.*\b((can|may|should|could) (she|he|i|we|babies)|lessons?|class|loves?|likes?|hates?)\b).*\bunder ?water\b|\bdrown(ed|ing|s)?\b|\bfell in(to)? the (\w+ )?(pool|pond|lake|river|hot tub|water)\b|\bface[ -]?(down|first) in (the )?(\w+ )?(water|tub|bath\w*|pool)\b|\b(water|tub|bath\w*|pool)\b.{0,10}\bface ?down\b|\b(went|slipped|slid) under(?=$|[.,!?;]| (the (water|bath)|in the|for)\b)|\b(face|head) (\w+ )?(went|was|is|slipped|fell|got) (in|under) (the )?(bath ?)?water\b|\b(face|head) (\w+ )?(went|was|is|slipped|fell|got) under\b(?=\s*$|[.,!?;]| (for|when|and|again|then)\b)"#, "underwater"),
            (vomits + #".{0,20}\bblood|\bblood\b.{0,15}\b(vomit\w*|puke|threw up|throw(s|ing)? up)\b|\bspit\w*\b.{0,10}\bblood|\bbloody vomit\b|\b(a lot of|lots of|so much|too much|full of|is all|pooping|passing) blood\b"#, "vomits blood"),
            (#"^(?!.*\b(prevent|avoid)\b).*\bdehydrat\w*|\b(eyes?\b.{0,15}\bsunken|sunken( \w+)? eyes?)\b|\b(no|hasn't|hasnt|has not|not|isn't|isnt|without|zero) (\w+ ){0,2}(pee|peed|peeing|urine|urinat\w*|wet diapers?)\b.{0,12}\b(all day|all night|today|since|in (\d|\w+ hours)|for (\d|\w+ hours))"#, "dehydrated"),
            (#"\brash\b.{0,30}\b(spread\w*|purple|fast|quickly|suddenly)\b|\b(purple|spreading|sudden) (\w+ )?(rash|spots?|dots)\b|\bstiff neck\b|\bneck\b.{0,15}\bstiff\b|\b(can't|cant|cannot|won't|wont) (move|bend) (her|his) neck\b|\bmeningitis\b"#, "rash"),
        ],
    ]

    /// In her first month this has its own line, among the signs of illness.
    private static let afterTheFirstMonth: [String: [String]] = ["breathing": [limbColor]]

    private static let byTopic: [String: [String]] = [
        "breathing": blueOrGray + [
            #"\b(not|isn't|isnt|doesn't|doesnt|stop(s|ped)?|can't|cant|cannot|couldn't|trouble|difficulty|problems?|struggl\w+|hardly|barely|no longer|hard to|hard time|labou?red)\b.{0,15}\bbreath"#,
            #"\bbreath(e|es|ing)?\b.{0,12}\b(trouble|hard|difficult\w*|stopp\w*|problems?)\b|\b(short|out) of breath\b|\bgasp|\bsuffocat|\bchok(e|es|ed|ing)\b(?! (hazard|risk))|\bstuck (in|down) (her|his) throat\b"#,
            // Air, without the word breath, and the silence of a baby who is choking.
            #"\b(struggl\w+|fight\w*|gasp\w*|desperate|hungry) for (air|breath)\b|\b(not|n't|cannot|no longer|barely|hardly) (\w+ )?get(ting)? (\w+ )?(air|breath)\b(?! (time|out))|\bcatch (her|his) breath\b"#,
            #"\b(can't|cannot|couldn't|unable to|not able to) (even )?(cry|make (a|any)( \w+)? (noise|sound)|make noise)\b(?! yet)|\b(no|without (a|any)) (sound|noise) (is |was )?(com(es|ing)|came) out\b|\bcrying without (a )?sound\b|\bstrang(l|ul)\w*|\b(cord|string|strap|ribbon|necklace|blind)\b.{0,20}\b(around|round) (her|his) neck\b"#,
            #"\b(ribs?|rib ?cage|tummy|belly|stomach|chest|neck|throat|skin)\b.{0,25}\b(suck|pull|cav|sink)\w* in\b|\b(suck|pull|cav|sink)\w* in\b.{0,20}\b(ribs?|rib ?cage|chest|neck|throat)\b|\b(nose|nostrils?)\b.{0,10}\bflar|\bflar\w* (\w+ )?(nose|nostrils?)\b|\bwheez"#,
        ],
        "seizure": [
            #"\bseiz(e|es|ed|ing|ure|ures)\b|\bconvuls|\b(febrile|epileptic) fits?\b"#,
            // "Jerky" is how a two-month-old moves.
            #"^(?!.*\b(sleep\w*|asleep|naps?|napping|hiccup\w*)\b).*(\b(arms?|legs?|limbs|body)\b.{0,20}\bjerk(s|ed|ing)?\b|\bjerk(s|ed|ing)?\b.{0,20}\b(arms?|legs?|limbs|body)\b)"#,
            #"\b(jerk|twitch|shak|trembl)\w*\b.{0,30}\b(won't stop|can't stop|uncontroll\w*|rhythm\w*)|\buncontroll\w* (\w+ )?(jerk|twitch|shak|trembl)"#,
            #"\b(jerk(s|ed|ing)?|twitch\w*|stiffen\w*)\b.{0,20}\b(in a row|over and over|again and again|repeatedly|in clusters?|one side)\b|\b(is|was|been|started|keeps|kept|and|she|he|baby|body) shak(ing|es) (all over|like crazy|violently|really (hard|bad\w*)|and (won't|wouldn't|not|can't|her eyes|his eyes|staring))\b"#,
            #"^(?!.*\b(my|back|period)\b).*\bspasms?\b|\bspasming\b|\bhaving (a )?fits?\b(?=\s*$|[.,!?;]| (what|and|help|now|right now|again|call)\b)"#,
            #"\b(stiff|rigid|star(e|es|ing|ed))\b.{0,40}\b(twitch|jerk|shak|tremb|won't (look|respond|blink)|wouldn't (look|respond|blink)|not (respond|blink))\w*|\b(twitch|jerk|shak|tremb)\w*\b.{0,30}\b(stiff|rigid|staring)\b"#,
            #"^(?!.*\b(sleep\w*|asleep|tired|drowsy|naps?|nurs\w*|feed\w*|milk)\b).*(\beyes?\b.{0,15}\broll\w*( (back|up)\b| \w+ (back|up)\b)|\broll\w* (her |his )?eyes? (back|up)\b)|\beyes (went|rolled|go|going) (up|back)\b.{0,30}\b(shak|stiff|jerk|twitch|limp)"#,
        ],
        "unresponsive": [
            #"\blifeless\b|\b(like|is|gone|feels) (a )?rag ?doll\b|\bnot there\b.{0,20}\beyes\b|\beyes\b.{0,20}\bnot there\b|\b(won't|not|can't|doesn't|isn't|wouldn't|didn't) (\w+ )?open(ing)? (her|his) eyes\b(?! (wide|fully|much|all the way|for (the|a) (photo|picture|camera)|in (the )?(sun\w*|light)))"#,
            #"\b(is|was|seems|looks|acts|acting|she's|he's|gone|been|so|really|very|totally|completely|kind of|still) out of it\b|\b(super|very|so|really|extremely|too|unusually|extra|oddly) drowsy\b(?! but (awake|calm))|\b(shook|shaking|shaken|poked|tickled|pinched) (her|him|the baby)\b.{0,20}\b(nothing|no (response|reaction)|won't|didn't|not|still asleep)\b|\b(won't|wouldn't|not|doesn't) (look|looking) at me\b.{0,20}\b(limp|sleepy|weak|out of it)\b"#,
            #"\bunresponsive\b|\bunconscious|\bnot conscious\b|\blost consciousness\b|\b(passed|blacked|knocked) out\b|\bfaint(ed|ing|s)?\b|(?<!\b(a|slight|small|bad) )\blimp\b|\b(lethargic|listless)\b|(?<!\b(head|neck) (is |is still )?)\bfloppy\b(?! (head|neck|ears?|hat|bunny))"#,
            #"\b(won't|wont|will not|can't|cant|cannot|couldn't|unable to|not able to|impossible to|hard to|difficult to) (get (her|him|the baby) to |be |\w+ )?(wake|rouse|woken|roused)\b(?! (\w+ )?(up )?(at|in|during|for|to|every|until|before|by) | (me|us|her (brother|sister)|his (brother|sister))\b)|\b(doesn't|doesnt|does not|didn't|didnt) wake( up)? (when i|no matter|even)\b"#,
            #"\b(isn't|isnt|not) (\w+ )?waking( up)?(?= at all| and\b| even| no matter| properly| fully|[.,!?;]|$)"#,
            #"\b(no|can't get (a|any)|not getting (a|any)) (response|reaction) (from|out of) (her|him)\b|\b(lying|laying|sitting) there staring\b|(\b(not|stopped|stops|no longer|barely|hardly)|n't) (\w+ )?(moving\b(?! (her|his|on|to|up|in(?! (the|her|his) (crib|cot|bed|bassinet|car ?seat|swing|bouncer|sling)\b)|house|much|around)\b)|respond(s|ing)?\b(?! to (her|his) name| to (\w+ )?(sounds?|noises?|voices?|music)))"#,
        ],
        "head": [
            shaken,
            #"(?<!\b(weight|intake|supply|average|temperature|temp|fever|percentile|count|feeds|milk|pacifier|paci|binky|bottle|cord|stump|sleep|tooth|socks?) (just |has |have )?)\bf(ell|allen)\b"# + notAFall,
            #"(?<!\b(cord|stump|scab|socks?|shoes?|pacifier|paci|binky|bandage|clip|bow)( (will|should|to|is|just|finally|always|usually|keeps?|starts?)){0,2} )\bfall(s|ing)?\b"# + notAFall + #"(?= (off|down|out of|from|over)\b)|\b(had|has|took|taken|after) (a|the|her|his) (\w+ )?(fall|tumble)\b|\btumbled\b|\broll\w* off\b|\b(she|he|baby) slipped\b(?! (up|past|through|into)\b)"#,
            // Out of somebody's hands, down with somebody, or down with the seat she was in.
            #"\b(slid|slipped|wriggled|squirmed|jumped|leaped|leapt|lunged|flipped|launched|rolled|dove|toppled|went) (\w+ ){0,2}(out of|off) (my|his|her|the|our|a) (\w+ )?(arms?|hands?|lap|grip|hip|shoulder|sling|carrier|crib|cot|bed|couch|sofa|table|counter|chair|high ?chair|stroller|pram|swing|bouncer|car ?seat|trolley|cart)\b"#,
            #"\b(tripped|slipped|fell(?!"# + dozedOff + #")|stumbled)\b.{0,25}\b(carrying|holding|with (her|him|the baby|baby) (in|on))\b|\b(she|he|baby) (hit|smashed into|crashed into|smacked) (the|a|an|our) (\w+ )?(wall|floor|ground|door|pavement|concrete|tiles?|step|dresser|corner|table)\b(?! (with|running)\b)"#,
            #"\b(car ?seat|stroller|pram|pushchair|buggy|high ?chair|bouncer|swing|walker|crib|cot|bassinet|shopping cart|trolley|dresser|bookcase|bookshelf|shelf|tv)\b.{0,15}\b(tipped|toppled|flipped|fell (over|on|down|off)|rolled (down|off|over|away)|collapsed|crashed)\b"#,
            #"\bgoose ?egg\b|\b(lump|dent|bruise|knot|egg|swelling|soft (lump|spot))\b.{0,15}\b(on|to|in) (her|his|the baby's) (\w+ )?(head|forehead|skull|temple|noggin)\b(?<!\bsoft spot (on|in) (her|his) head)|\bnoggin\b.{0,20}\b(bump|bang|bonk|hit|hurt|bruis|table|floor|door|wall)|\b(bump|bang|bonk|hit|whack|smack|knock|crack)\w*\b.{0,15}\b(noggin|heads|temple)\b"#,
            #"\b(hit|hits|hitting|bumped|bump(s|ing)? (her|his)|a (\w+ )?bump|bang\w*|bonk\w*|whack\w*|knock\w*|smack\w*|cracked (her|his)|struck|landed|fell|fall\w*|dropped)\b(?!.{0,20}\b(milestone|percentile)).{0,20}\b(head|skull|forehead)\b"#,
            #"\b(head|skull|forehead)\b.{0,20}\b(injur\w*|bumped|banged|smacked|hit(?! (\d|the \d)))\b|\binjur\w*\b.{0,10}\bhead\b|\bconcuss|\bcar (crash|accident|wreck)\b|\b(slam\w*|shut|crash\w*|came down)\b.{0,10}\b(on|into|against) (her|his) (\w+ )?head\b|\bhead ?butt\w*"#,
            #"\bdropped (the|my|our) (baby|daughter|son|little (girl|boy))\b|\bdropped (her|him)(?=$|[.,!?;]| off (the|my|our|a)\b| (on|onto|from|and|while|down|by|when|in|this|last|today|yesterday|accidentally|out|getting|just|earlier)\b)"#,
        ],
        "battery": [
            swallowed + #".{0,40}\bbatter(y|ies)\b"#, #"\bbatter(y|ies)\b.{0,40}"# + swallowed, #"\b(button|coin|lithium)[ -](cell )?batter"#, #"\bswallow(s|ed)? something\b"#,
            #"\b(coin|button) cells?\b|\bbatter(y|ies)\b.{0,30}\b(missing|disappeared|went missing|can't find|cannot find|can't see)\b|\b(remote|toy|tea ?light|key ?fob|scale|thermometer|little|small|tiny|flat|round|button|coin)\b.{0,40}\bbatter(y|ies)\b.{0,30}\b(gone|missing|lost|fell out)\b|\b(can't|cannot|couldn't) find (the|one of the|a) (\w+ ){0,2}batter"#,
        ],
        "swallowed": [
            swallowed + #".{0,40}\b(magnet(s|ic)?|water beads?)\b"#, #"\b(magnet(s|ic)?|water beads?)\b.{0,40}"# + swallowed,
            #"\b(swallow\w*|ingest\w*)\b.{0,40}"# + object, #"\b(a|an|the|some|my|our|her|his|that) (\w+ )?"# + object + #".{0,40}\b(swallow\w*|ingest\w*)\b"#, #"\bate\b.{0,12}"# + object,
            #"\b(can't|cannot|can hardly|can barely|unable to|not able to) (even )?swallow\b|\b(trouble|difficulty|problems?) swallowing\b"#,
            #"\bswallow(s|ed)? (something|an object|(a )?(part|piece) of (her|his|the|a) \w+)\b|\bstuck (in|down) (her|his) throat\b"#,
            // Whatever it was, if it isn't food: "swallowed a hair band", "swallowed a bit of her sponge".
            #"\bswallowed\b(?!.{0,30}("# + food + #"|\b(batter(y|ies)|pills?|tablets?)\b|"# + household + #"))(?= (an?|some|the|my|her|his|one|part|piece|tiny|small|little|\w+ \w+))(?! ((it|that|this|them|him|her|just|fine|well|ok|okay|normally|again|and|but|when|while|properly|more|less|very|really|all|most|half)\b))"#,
            smallThing + #".{0,20}\b(in|into) (her|his) (mouth|throat)\b"#, #"\bate\b.{0,20}\b(paper|cardboard|foil|sponge|plastic|sticker|cotton|tissue|wipe|diaper|stuffing|string|foam|metal|hair (tie|band|clip)|rubber band|eraser|wrapper|chalk|candle|wax|styrofoam|gravel|sand)\b"#,
            #"\b(magnets?|beads?|coins?|screws?|buttons?|marbles?)\b.{0,30}\b(missing|gone|can't find|disappeared|now (there's|there (is|are)|i (only )?(have|see|count)) )|\b(broken?|chewed|chewing|bit|bitten|found (her|him))\b.{0,50}\b(piece|part|bit|chunk|cap|lid|top|wheel|eye)\b.{0,15}\b(missing|gone)\b"#,
        ],
        "nose": [
            smallEnough + ".{0,25}" + intoHerNose,
            #"\b(stuck|sticks?|sticking|shov\w*|pushed|stuffed|jammed|lodged|wedged) (?!in\b)([\w'&-]+ ){1,5}"# + intoHerNose + meantForThere,
            #"\b(stuck|lodged|wedged|jammed) ((way|deep|far|right|all the way) )*"# + intoHerNose + meantForThere,
            #"\b(side of (her|his) nose|nostril)\b.{0,40}\b(smells?|smelly|stinks?|stinky|foul)\b|\b(smelly|stinky|foul|bad smell\w*)\b.{0,40}\b((one|left|right) side of (her|his) nose|nostril)\b"#,
        ],
        "eye": [
            speck + #".{0,25}\b(in|into|inside) (her|his) (\w+ )?(eyes?|eyeballs?)\b(?! (that|looks?|smiles?)\b)"#,
            #"\b(scratched|scraped|poked|jabbed|stabbed|clawed) (?!(me|my|us)\b)(\w+ )?((in|on|near) )?(the |her |his )?(\w+ )?eye(s|ball)?\b(?! ?(brows?|lids?|lash\w*)\b)"#,
            #"\b(hit|punched|kicked|elbowed|smacked|cut|hurt|injured|struck) (?!(me|my|us)\b)(\w+ )?((in|on) )?(the |her |his )(\w+ )?eye(ball)?\b(?! ?(brows?|lids?|lash\w*)\b)"#,
            #"\b(scratch|cut|blood|bleeding|splinter|stick|pencil|branch) (on|in|to|from) (her|his) (\w+ )?eye(ball)?\b|\beye(ball)?('s| is| was| got)? (\w+ )?(bleeding|scratched|poked|punctured|injured|cut)\b|\bscratched cornea\b|\bcorneal? (scratch|abrasion)\b|\beye injur\w*"#,
            #"^(?!.*\b(goop\w*|gunk\w*|goo|gooey|crust\w*|discharge|pus|sticky|stuck|glued|sleepy|asleep|pink ?eye)\b).*\b(won't|can't|cannot|not|isn't|doesn't|couldn't) (\w+ )?open(ing)? (her|his) (left |right |one |hurt |bad )?eye\b"#,
        ],
        "bite": [
            animal + #"('s)? .{0,20}\b(bit|bites|bitten|biting|nipped|attacked|mauled)\b(?!( at| into| on| through)? (me|us|my|(her|his) tongue)\b)(?!( at| into| on| through)? "# + aThing + ")",
            animal + #" .{0,20}\b(scratched|scratches|scratching|clawed) (?!"# + aThing + #")(her|him|the baby|baby|my (\w+ )?(baby|son|daughter|toddler|kid|child|girl|boy))\b(?!.{0,15}\beye(ball)?s?\b)"#,
            #"\b(bit|bitten|bites?|nipped|attacked|mauled|clawed|scratched|scratch(es)?|scratch marks?) (\w+ ){0,5}(by|from) (\w+ ){0,3}"# + animal,
            #"(?<!\b(hot|corn|stuffed|toy) )\b(dog|cat|puppy|kitten|animal|rat|bat|raccoon|squirrel|hamster|horse|monkey)('s)? (bites?|scratch(es)?)\b(?! (the|a|at|up|on the) )|\brabies\b(?! (shots?|vaccin\w*))|\ba bat (\w+ ){0,2}(in|inside|near|on) (her|his|the|our) (\w+ )?(room|crib|nursery|bedroom|house|bed)\b"#,
        ],
        "finger": [
            notToPreventIt + fingers + ".{0,25}" + shut + #".{0,25}"# + door,
            notToPreventIt + shut + " (on )?" + fingers + ".{0,20}" + door,
            notToPreventIt + shut + ".{0,20}" + door + #" on (?=her|his|the)"# + fingers,
            notToPreventIt + door + #".{0,25}\b(slam\w*|shut|clos\w*|crush\w*|pinch\w*|smash\w*|squash\w*|squish\w*|caught|got|fell|came down)\b( down)?( on)? (?=her|his)"# + fingers,
            slammed + #" (?=her|his)"# + fingers + #"|\b(her|his) (\w+ )?(fingers?|thumb|hand|toes?) (got |was |were |is |are |been )(\w+ )?"# + slammed,
            #"\bblood under (her|his|the|a) (\w+ )?(finger|toe)? ?nail\b|\b(finger|toe) ?nail (\w+ ){0,2}(ripped|torn|tore|came|hanging) off\b|\b(ripped|tore|torn) (off )?(her|his) (\w+ )?(finger|toe) ?nail\b|\b(tip of (her|his) (\w+ )?(finger|thumb|toe)|finger ?tip)\b.{0,15}\b(off|cut|gone|missing|sliced|severed)\b|\b(cut|sliced|chopped|took|severed) (off )?(the |her |his )(end|tip) (off )?of (her|his) (\w+ )?(finger|thumb|toe)\b"#,
            #"\b(broke|broken|fractured|dislocated|jammed|crushed) (her |his |a |the )?(\w+ )?(finger|thumb|toe)s?\b|\b(her|his) (\w+ )?(finger|thumb|toe)s? (is |looks |might be |may be |could be |was )(\w+ )?(broken|fractured|dislocated)\b"#,
        ],
        "limb": [
            wont + #" (\w+ ){0,3}(stand(ing)?(?! (up )?on one)|walk(ing)?|step(ping)?|us(e|ing)|mov(e|ing)|lift(ing)?|bend(ing)?|straighten(ing)?|rais(e|ing))\b.{0,25}"# + limb + #"(?! (yet|when she's older)\b)"#,
            // Weight, or no leg at all: "she won't walk since she fell."
            wont + #" (\w+ ){0,2}(put|putting|bear|bearing) (\w+ )?(weight|pressure)\b(?!.{0,20}\b(legs|feet|yet)\b)|"# + wont + #" (\w+ ){0,2}(put|putting) (her|his) foot down\b"#,
            wont + #" (\w+ ){0,2}(walk|walking|stand|standing)( (up|anymore|any more|on it|at all|now|today))* (since (she|he|her|his|the|a|yesterday|last|this)|after (she|he|a|the|her|his) (\w+ )?(fell|fall|slide|slid|jump\w*|trampoline|tumble|trip\w*|bounce\w*))\b"#,
            #"\blimping\b|\bwalk(s|ing)? (\w+ )?with a limp\b|\b(has|have|got|developed) a (\w+ )?limp\b(?! \w+ (body|arm|leg))|\bfavou?ring (one|her|his) (\w+ )?(leg|foot|side|arm|ankle)\b"#,
            #"\b(pulled|yanked|tugged|jerked|lifted|swung|picked|grabbed|dragged)\b.{0,25}\b(by|on) (her|his|the|one|both) (\w+ )?(arms?|hands?|wrists?)\b.{0,50}\b(won't|not|can't|doesn't|isn't|cry\w*|cri(es|ed)|scream\w*|hurts?|pop(ped)?|click(ed)?|crack|hang\w*|dangl\w*|limp|pain)\b"#,
            limb + #" (is |looks |just |was |seems |might be |may be |could be |hangs )?(\w+ )?(broken|bent|crooked|deformed|dislocated|fractured|hanging|dangling|out of (its |the )?(socket|joint))\b"#,
            fromAShotOrASting + #"\b(broke|broken|fractured|dislocated|twisted|sprained|injured|hurt) (her |his |a |the )?(\w+ )?"# + limb,
            #"\b(nursemaid'?s?|pulled|popped|dislocated) elbow\b|\bbroken bone\b|\bbroke a bone\b|\b(broke|broken|fractured) (her |his |a )?collar ?bone\b|\b(arm|elbow|shoulder|wrist) popped\b"#,
            fromAShotOrASting + limb + #"( joint)? (is |looks |got |all |has |seems )?(\w+ )?(swollen|swelling|swelled( up)?|puffed up)\b"#,
            fromAShotOrASting + #"\bswollen (\w+ )?"# + limb,
        ],
        "poison": [
            #"(?<!food )\bpoison\w*\b(?! (ivy|oak|sumac))|\boverdos|\bswallow(s|ed)? something\b|\b(ate|drank|eaten) something (bad|toxic|off the floor|(she|he) shouldn't|from the (floor|trash|garbage|garden|yard|cabinet))"#,
            // "I had a cigarette before she ate" is about the parent.
            #"^(?!.*\b(i|i've) (just )?(eat|ate|drink|drank|take|took|have|had)\b).*"# + swallowed + #".{0,40}"# + household,
            household + #".{0,30}(\bswallow\w*\b|\bin (her|his) mouth\b)"#, #"\bswallow(s|ed)? (\w+ ){0,2}tablets?\b"#,
            #"\b(too (much|many)|double|triple|twice the|wrong|extra) (\w+ ){0,2}(doses?|dosage|pills?|"# + medicine + #")\b"#,
            #"\b(gave|given|give)\b.{0,30}\b(doses?|"# + medicine + #")\b.{0,12}\btwice\b(?! (a|per|each|daily))|\bboth (of us )?gave\b.{0,25}\b"# + medicine + #"\b"#,
            // Vitamins are given every day: only a lot of them, out of the bottle.
            #"\b(ate|eaten|eating|swallowed|took|had|drank|chewed|got) ((like|about|maybe|around|probably) )?((a (whole )?(bunch|handful|lot|ton|load|pile|few|mouthful|box|bottle|pack|bag|jar)|lots|loads|half (a|the) (bottle|box|pack|bag|jar)|(the |a )?whole (\w+ )?(bottle|box|pack|bag|jar)) of|several|extra|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|[4-9]|\d{2}) (\w+ ){0,2}(vitamins|gumm(y|ies))\b(?! (water|bears?|worms?))"#,
            #"\b(ate|eaten|swallowed|chewed)( up)? (all|the rest) (of )?(the|my|our) (\w+ )?(vitamins|gummies)\b"#,
            #"^(?!.*\b(i|we) (\w+ )?open).*(\b(pills?|tablets?|"# + medicine + #")\b( (bottle|box|pack|packet|jar))?.{0,20}\b(open|opened)\b.{0,30}|\bopened\b.{0,25}\b(pills?|tablets?|"# + medicine + #")\b.{0,25})\b(ate|eaten|eating|swallowed|drank|chewed|chewing|missing|gone|empty)\b"#,
            #"\b(ate|eaten|eating|took|taken|swallowed|chewed|licked|got|had|found) (one|two|three|some|a (few|couple|bunch|handful|lot)|half|part|all|any|\d+) (of )?(my|our|((her|his|my|our|the) )?\w+'s(?<!today's)(?<!tonight's)(?<!yesterday's)) (\w+ ){0,2}(pills?|tablets?|capsules?|vitamins?|iron|"# + strong + #")\b"#,
            #"\b(empty|emptied|half[- ]empty|open)\b (\w+ ){0,3}(bottle|box|pack|packet|jar|strip)\b.{0,30}\b(beside|next to|near|by|with|in front of) (her|him)\b|\bempty\b.{0,20}\b(pills?|tablets?|gummy|gummies|"# + medicine + #")\b|\b(pills?|tablets?|gummy|gummies|"# + strong + #")\b.{0,15}\b(bottle|box|pack|packet|jar) (\w+ )?(is|was) (\w+ )?(empty|open)\b"#,
            #"\bdouble[- ]?dos(e|ed|ing)\b|\boverdid\b.{0,15}\b"# + medicine + #"\b|\b(doses?|"# + medicine + #")\b.{0,30}\b(by mistake|by accident|accidentally|too soon|too often|too many times|too close together|too early)\b|\b(by mistake|by accident|accidentally)\b.{0,25}\b(doses?|"# + medicine + #")\b"#,
            #"\b(gave (her|him)|she|he|baby)( \w+){0,2} (my|our|adult|grown-up|(her|his) (brother|sister|twin)'s|(someone else|grandma|grandpa|mom|mommy|dad|daddy|the dog|the cat)'s) (\w+ )?(pills?|"# + medicine + #")\b"#,
            #"\b(got (into|(a )?hold of)|(handful|mouthful) of)\b.{0,25}\b"# + medicine + #"\b"#,
            #"\b(she|he|baby|who)( \w+)? (drank|ate|chewed|swallowed) (?!(all )?(her|his) )(\w+ ){0,5}"# + strong + #"\b|\b(she|he|baby)( \w+)? (drank|swallowed|sipped)\b.{0,15}\b(alcohol|wine|beer|vodka|liquor)\b"#,
            #"\b(drank|ate|emptied)\b.{0,20}\b(bottle|pack|packet|box|jar) of (\w+ )?"# + medicine + #"\b|\b(times|x) (the|her|his) (\w+ )?dose\b"#,
            #"^(?=.*\b"# + medicine + #"\b).*\b(gave|given|had|took)\b.{0,40}\binstead of (\d|half|a\b|one|two|once)"#,
            #"^(?!.*\b(milk|formula|bottle)\b).*\b(gave|given|had|took)\b.{0,20}\b([1-9]|1[0-5])([.,]\d+)? ?(ml|mls|drops|teaspoons?|tsps?|syringes?) instead of\b|\b(wrong|bigger|adult) (syringe|bottle of medicine|spoon)\b"#,
            #"\bmix(ed|ing)? up (\w+ ){0,3}"# + medicine + #"\b|\b"# + medicine + #"\b.{0,60}\b(not knowing|didn't (know|realize|realise|see)|without (knowing|realizing|realising)|forgot (that )?(i|he|she|we)|already (gave|given|had) (it|one|some|a dose))\b"#,
            // Something of ours, or from the garden.
            #"\bfound (\w+ )?(with|eating|chewing|holding|sucking|playing with) .{0,20}\b(pills?|tablets?|"# + strong + #")\b|\b(pills?|tablets?|birth control)\b.{0,40}\b(missing|gone|can't find)\b|\b(child|she|he|baby|toddler|son|daughter|dd|ds)\b.{0,20}\b(took|ate|had|swallowed|chewed|got)\b.{0,15}\b(adult|grown-?up)\b.{0,20}\b(pills?|tablets?|dose|"# + medicine + #")\b"#,
            #"\b(ate|eaten|eating|swallowed|chewed|chewing|bit|licked|put)\b.{0,20}\b(berr(y|ies)|mushrooms?|toadstool|leaf|leaves|plant|flowers?|seeds?|bulb|petals?|acorn|sap)\b.{0,30}\b(garden|yard|outside|park|bush|tree|woods|ground|unknown|don't know|not sure|wild|pot|houseplant)\b|\b(is|are|was|be|possibly|it's)( \w+){0,2} (toxic|poisonous)\b"#,
        ],
        "burn": [
            #"^(?!.*\bcalorie).*\bburn(ed|t|s)?\b(?! (out|through|off|cream))|\bburning (her|his) \w+|\bscald|\belectrocut|\belectric(al)? shock\b|\bsmoke inhal|\bbreath\w* in (the |some )?smoke\b|\b(house|room|kitchen|apartment|crib) (is |was |caught )?(on )?fire\b|\bescaped (a|the) fire\b"#,
            #"\b(hot|boiling) (\w+ )?(coffee|tea|water|oil|soup|milk|stove|oven|pan|iron|radiator)\b.{0,30}\b(on (her|him)|over (her|him)|spill\w*|spilt|grabbed|touched)\b|\b(spill\w*|spilt|touched|grabbed)\b.{0,20}\b(hot|boiling|coffee|tea|stove|oven|iron)\b(?!.{0,15}\b(blanket|sheets?|crib|bed|onesie|rug|carpet|couch|sofa|floor|table|book|phone|laptop)\b)"#,
            // Without the word: a hot drink on her, something hot in her hand, what the skin looks like, a socket.
            #"\b(coffee|tea|cocoa|hot chocolate|kettle|soup|broth|gravy|porridge|noodles|boiling water|hot water|steam)\b.{0,25}\b(on|over|down|onto) (((her|his|the baby's|my baby's|my \w+'s) (\w+ )?(skin|hands?|arms?|legs?|face|feet|foot|body|tummy|belly|stomach|back|head|neck|chest|fingers?|lap|thighs?|shoulder)\b)|(her|him|herself|himself|my baby|the baby|baby)(?=\s*$|[.,!?;]| (and|by|while|when|just|this|today|she|he|it|what|help)\b))"#,
            #"\b(grabbed|touched|put (her|his) (hand|finger|fingers|palm|face|foot) on|hand on|fell (on|onto|against)|pulled|leaned on|walked into|sat on|stepped on)\b.{0,20}\b(hair ?(curler|straightener|dryer)|curling (iron|wand)|curlers?|straighteners?|flat iron|tongs|kettle|stove(top)?|oven|iron|hob|radiator|heater|candle|grill|bbq|barbecue|fireplace|wood ?burner|light ?bulb|exhaust|toaster|fire pit|campfire|hot plate|glue gun)\b"#,
            #"\bblister\w*\b.{0,30}\b(stove|oven|iron|hot|kettle|coffee|tea|bath|sun|fire|candle|radiator|hob)\b|\b(stove|oven|iron|hot|kettle|coffee|tea|soup|fire|candle|radiator|hob)\b.{0,40}\b(blister\w*|peel\w*|bright red|screaming)\b|\b(water|bath|bottle|milk|food)\b.{0,15}\btoo hot\b.{0,30}\b(red|skin|blister\w*|scream\w*|mouth|tongue)\b"#,
            #"\b(finger|fingers|hand|fork|knife|keys?|pin|spoon|something|metal|tongue|put|stuck|poked|pushed)\b.{0,30}\b(in|into|inside) (the|an?|our) (\w+ )?(outlet|socket|plug)s?\b|\bzapp?ed\b|\bgot (a |an )?(\w+ )?shock(ed)?\b|\bshocked (by|herself|himself)\b|\b(bit|bitten|chewed|chewing) (on |through |into )?(\w+ ){0,3}(cable|wire|charger|power cord|extension cord|electrical cord)\b"#,
        ],
    ]
}
