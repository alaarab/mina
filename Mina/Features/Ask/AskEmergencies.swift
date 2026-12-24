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
        // Dictation and the keyboard both type a curly apostrophe.
        let asked = question.replacingOccurrences(of: "\u{2019}", with: "'"), isNewborn = Emergencies.isFirstMonth(ageDays: ageDays)
        return Emergencies.topics.compactMap { topic -> Emergencies.Topic? in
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
        .map { $0.written(for: region) }
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] {
        (Array(byTopic.values) + Array(afterTheFirstMonth.values)).flatMap { $0 } + byLine.values.flatMap { $0 }.flatMap { [$0.asked, $0.line] }
    }

    private static let color = #"(blue|bluish|gr[ae]y|purple)"#
    /// Asleep, behind, off the breast, off her curve: she is fine.
    private static let notAFall = #"(?! ((back|right|fast|straight|sound) )?(asleep|to sleep|behind|ill|in love|short|within|(below|under) (the )?(average|\d+)|apart|to \d+|from \d+|out(?! of)|out of (her|his) mouth|off (the |my |her |his )?(\w+ )?(breast|boob|nipple|latch|bottle|curve|chart))\b)"#
    private static let swallowed = #"\b(swallow\w*|ate|eaten|eating|ingest\w*|chew\w*|lick\w*|drank|drinking|got (into|hold of)|(in|into|up|down) (her|his) (mouth|nose|ear|ears|throat)|stuck)\b"#
    private static let household = #"\b(bleach|ammonia|detergent|laundry (pod|pac|soap)s?|dishwasher (pod|tablet|soap)s?|pods?|cleaners?|cleaning (product|fluid|spray|solution|stuff)s?|disinfect\w*|sanitizer|antifreeze|gasoline|petrol|kerosene|lamp oil|pesticides?|insecticide|weed ?killer|paint thinner|nail polish|perfume|mouthwash|windex|lysol|clorox|rubbing alcohol|vape|nicotine|cigarettes?|cannabis|marijuana|edibles?|pills?|wild mushrooms?|house ?plants?|soap|shampoo|toothpaste|lotion|sunscreen|glue|paint|crayons?)\b"#
    private static let medicine = #"(medicines?|medications?|meds|tylenol|acetaminophen|paracetamol|calpol|ibuprofen|motrin|advil|benadryl|melatonin|drops|vitamins?|iron|syrup)"#
    /// Ones no parent gives as food or a daily drop, so "she drank the Tylenol" is enough.
    private static let strong = #"(medicines?|medications?|tylenol|acetaminophen|paracetamol|calpol|ibuprofen|motrin|advil|benadryl|melatonin|cough syrup)"#
    private static let object = #"\b(coins?|penny|nickel|dime|quarter(?! of)|buttons?|beads?|toys?|marbles?|legos?|pins?|needle|screws?|nails?|staples?|earrings?|ring|jewelry|paper ?clips?|glass(?! of)|plastic|rocks?|pebbles?|stones?|balloon)\b"#

    /// Not soap, shampoo or lotion: the AAP calls those harmless to the eye.
    private static let chemical = #"\b(bleach|ammonia|detergent|laundry (pod|pac)s?|dishwasher (pod|tablet)s?|cleaners?|cleaning (product|fluid|spray|solution|stuff)s?|disinfect\w*|antifreeze|gasoline|petrol|kerosene|lamp oil|pesticides?|insecticide|weed ?killer|paint thinner|nail polish remover|chemicals?|drano|lye|acid|poison|windex|lysol|clorox|pine-?sol)\b"#
    private static let limbs = #"\b(hands?|feet|foot|arms?|legs?|fingers?|toes?)\b"#
    private static let limbColor = limbs + #"( \w+){0,3} "# + color + #"\b(?! (socks?|shoes?|booties|mittens?|gloves|pants|blanket|toy))|\b"# + color + #" "# + limbs
    private static let vomits = #"\b(vomit\w*|threw up|throw(s|ing|n)? up|puk(e|ed|es|ing))\b"#

    /// Long lists: what was asked, and words of the lines that are about it.
    private static let byLine: [String: [(asked: String, line: String)]] = [
        "newborn": [
            (#"\bnot (herself|himself)\b|\bsomething('s| is) (really |very )?(wrong|off)\b|^(?!.*\b(poop|poo|stools?|diaper|rash|cord|stump)\b).*\b(acting|looks?|looking|seems?) (really |very |so |a (bit|little) )?(weird|strange|odd|funny|off|different(ly)?|wrong|abnormal)\b(?! (from|every|than (her|his|my)))|\bout of it\b|\b(quieter|calmer) than (usual|normal|before)\b"#, "looks or acts changes"),
            (#"\bmoan\w*|^(?!.*\b(poop\w*|poo|push\w*|strain\w*|gas|gassy|stretch\w*)\b).*\bgrunt\w*"#, "moan or grunt"),
            (#"^(?!.*\b(neck|head|supply|suck\w*|latch\w*|cry)\b).*\b(very|so|really|too|seems|looks|feels|is|she's|he's) (\w+ )?weak\b"#, "very weak"),
            (#"\b(vomit\w*|spit\w*|threw|throw\w*|puk\w*)\b.{0,20}\b(green|bile)\b|\b(green|bile)\b.{0,10}\b(vomit\w*|spit\w*|puke)\b|\bgreen\b.{0,25}\b(her|his) mouth\b|\bbilious\b"#, "vomit is green"),
            (#"\b(limp|floppy)\b(?! (hat|bunny|ears?))|\bmov(es|ing) (much |a lot |way )?less\b|\b(not|isn't|isnt|barely|hardly) moving (as |very |that |so )?much\b|\bless (active|movement)\b|\b(hardly|barely) mov(es|ed)\b|\b(doesn't|doesnt|isn't|isnt|not) (\w+ )?mov(e|ing) (\w+ )?(much|a lot)\b(?! at night)|\bstopped (kicking|moving)\b|\brag ?doll\b|\b(no|low|poor) (muscle )?tone\b"#, "floppy"),
            (#"\b(weak|poor|bad)(ly)?\b.{0,12}\b(suck\w*|latch)\b|\b(suck\w*|latch)\b.{0,15}\b(weak\w*|poor(ly)?)\b|\b(can't|cant|cannot|won't|wont|not|isn't|isnt|doesn't|doesnt|stopp\w*|barely|hardly) (\w+ )?suck(s|ing)?\b(?! (\w+ ){0,3}(thumb|hands?|fingers?|fist|pacifier|paci|binky)\b)"#, "suck"),
            (#"\b(weak|strange|weird|odd|different|unusual|high[- ]pitched)( \w+)? cr(y|ies|ying)\b(?!.*\bhungry\b)|\bcr(y|ies|ying)\b.{0,20}\b(weak\w*|strange\w*|weird\w*|odd|different\w*|changed|high[- ]pitched|hoarse|faint|very quiet|quieter)\b"#, "cry has changed"),
            (#"\bcough\w*|\bdiarrh?o?ea\b|"# + vomits + #"|\b(she|he|baby)('s| is| looks| seems| got| gets| may be| might be)? (\w+ )?(sick(?! of)|ill|unwell)\b|^(?!.*\b(i|i've|we|we've) (\w+ )?(have|had|got|caught)\b).*\b(has|have|had|got|caught|getting|with) (a |the |my |our |his |her (brother|sister)'s )(\w+ )?(cold|flu|virus|infection)\b|\brunny nose\b|\bunder the weather\b|\bhas the runs\b"#, "sign of illness"),
            (#"\b(won't|wont|not|doesn't|doesnt|have to|has to|having to|need to|needs to|hard to) (keep )?(be )?(wake|waking|woken|rouse)\b(?=.{0,15}\b(eat|feed\w*|nurse|bottles?|milk)\b)(?<!\b(do|should|if|when) (i|we) .{0,15})"#, "feeding has changed"),
            (AskSafety.notEating, "feeding has changed"),
            (#"\b(not|isn't|isnt|doesn't|doesnt|hasn't|hasnt|barely|hardly) (\w+ )?(feed(ing)?|fed|nurs(e|ing|ed)|eat(ing)?) (\w+ )?(well|much|properly)\b|\b(eat|eats|eating|ate|feeds|feeding|nurses|nursing|drinks|drinking|drank|takes|taking|took) (much |a lot |way |a bit |a little )?less\b|\bpoor (feeding|feeder|appetite)\b|\b(feeds|feeding|eats|eating) poorly\b"#, "feeding has changed"),
            (#"^(?!.*\b(save|saved|reuse|keep|store|fridge|leftover)\b).*\b(not|can't|cant|won't|wont|doesn't|doesnt|isn't|isnt|didn't|didnt|never) (\w+ )?finish(ing|es|ed)?\b.{0,20}\b(feed\w*|bottles?|milk|eating)\b"#, "feeding has changed"),
            (#"\bsweat\w*\b.{0,25}\b(feed\w*|eat\w*|nurs\w*|bottles?|breast\w*)\b|\b(feed\w*|eat\w*|nurs\w*|bottles?|breast\w*)\b.{0,20}\bsweat"#, "sweats"),
            (#"^(?!.*((\bnot|n't|\bnever) (\w+ )?sle(ep|pt)|\bon (me|us)\b|\bwhat time\b)).*\bsle(ep|eps|eping|pt)\b.{0,12}\b(a lot|so much|too much|(more|longer) than (usual|normal|before)|(so |much |a lot |way )more|all day|all the time|non-?stop|constantly|(18|19|2[0-4]) hours)\b(?! (better|less|longer|at night))|\basleep (all|most of the) day\b|\b(only|just) wants to sleep\b|\ball (she|he) does is sleep\b"#, "sleeps more"),
            (#"\b(sleepier|drowsy)\b|^(?!.*\b(i'm|im|i am|we're|we are|me)\b).*\b(very|so|too|really|extra|unusually) (sleepy|tired)\b|\b(won't|wont|can't|cant|doesn't|doesnt|not|hard to) (\w+ )?stay(ing)? awake\b|\b(can't|cant|cannot|couldn't|hard to) keep (her|him|the baby|my baby) awake\b|\b(barely|hardly) wak(es|ing|ed)\b|\bwoke(n)? up less\b|\b(doesn't|doesnt|didn't|didnt) want to wake\b"#, "sleeps more"),
            (limbColor + #"|^(?!.*\b(poop|poo|stools?|diaper|pee|urine)\b).*\b(pale|mottled|marbled|white as|(lost|has no) (her |his |any )?colou?r)\b"#, "arms or legs"),
            (#"\b(soft spot|fontanel\w*)\b.{0,20}\b(swell\w*|swoll\w*|bulg\w*|puff\w*|raised|sticking|sticks|hard|tense)\b|\b(swollen|bulging|puffy|raised|hard|bulge|bump|lump|swelling)( (on|in|over|at) (her|his|the))? (soft spot|fontanel)"#, "soft spot"),
            (AskSafety.fever, "has a fever"),
            (#"\b(low|below|under|dropp\w*|fell|falling)\b.{0,15}\btemp(s|erature)?\b(?! (outside|in (the|her)))|\btemp(s|erature)?\b.{0,20}\b(low|below|under|dropp\w*|fell|falling|3[0-5]([.,]\d+)?|9[0-5]([.,]\d+)?|96([.,][0-7])?)\b|\b(9[0-5]([.,]\d+)?|96([.,][0-7])?) ?(°|f\b|degrees)|\b3[0-5]([.,]\d+)? ?(°|c\b|degrees)|\btemp(s|erature)?\b.{0,15}\b(won't|wont|not|doesn't|doesnt|isn't|isnt) (com(e|ing)|go(ing)?) up\b|^(?!.*\b(hands?|feet|foot|fingers?|toes?|nose)\b).*(\b(she|he|baby|body|chest|tummy|skin) (feels|is) (\w+ )?cold\b(?! (at night|in here|in the))|\bcold to the touch\b)"#, "temperature is below"),
        ],
        "contact": [
            (#"("# + chemical + #"|\b(sanitizer|rubbing alcohol)\b).{0,30}\b(in|into|near) (her|his|the) (\w+ )?(eyes?|face)\b|\beyes?\b.{0,30}"# + chemical, "eyelid"),
            (chemical + #".{0,30}\b(on|onto|over) ((her|his) (\w+ )?(skin|hands?|arms?|legs?|face|feet|foot|body|tummy|belly|stomach|back|head|hair|neck|chest|fingers?)\b|(her|him|herself|himself)\b(?=$|[.,!?;]| (and|by|while|when|just|this|today)\b))|\b(skin|hands?|arms?|legs?|face)\b.{0,20}\b(touched|covered in|splashed)\b.{0,15}"# + chemical + #"|\b(she|he|baby)( \w+)? touched\b.{0,12}"# + chemical, "clothes"),
            (#"\bfumes\b|\bgas leak\b|\bgas smell\b|\bsmells? (of )?gas\b|\bcarbon monoxide\b|\bmix\w*\b.{0,15}\b(bleach|ammonia)\b|\b(breath\w*|inhal\w*|sniff\w*)\b.{0,20}"# + chemical, "fumes"),
        ],
        "other": [
            (#"^(?!.*\b(i|i'm|im|i've|my|nipples?|a little|a bit|slightly|spotting)\b).*\bbleed(s|ing)\b|(\bbled|bleed\w*|\bblood)\b.{0,25}\b(won't|wont|doesn't|doesnt|can't|cant|not) (\w+ )?stop|\bstop the bleeding\b|\bgushing\b|\bblood everywhere\b|\blosing (\w+ ){0,4}blood\b"#, "bleeding"),
            (#"\ballergic reactions?\b|\banaphyla\w*|\bepi-?pen\b|\bhives\b|\b(lips?|tongue|face|throat)\b.{0,15}\b(swell\w*|swoll\w*|puff\w*)\b|\b(swollen|puffy|swelling) (\w+ ){0,2}(lips?|tongue|face|throat)\b"#, "allergic"),
            (#"^(?!.*\b((can|may|should|could) (she|he|i|we|babies)|lessons?|class|loves?|likes?|hates?)\b).*\bunder ?water\b|\bdrown(ed|ing|s)?\b|\bfell in(to)? the (\w+ )?(pool|pond|lake|river|hot tub|water)\b|\bface ?down in (the )?(\w+ )?(water|tub|bath\w*|pool)\b|\b(water|tub|bath\w*|pool)\b.{0,10}\bface ?down\b|\b(went|slipped|slid) under(?=$|[.,!?;]| (the (water|bath)|in the|for)\b)|\b(face|head) (\w+ )?(went|was|slipped|fell) (in|under) (the )?(bath ?)?water\b"#, "underwater"),
            (vomits + #".{0,20}\bblood|\bblood\b.{0,15}\b(vomit\w*|puke|threw up|throw(s|ing)? up)\b|\bspit\w*\b.{0,10}\bblood|\bbloody vomit\b|\b(a lot of|lots of|so much|too much|full of|is all|pooping|passing) blood\b"#, "vomits blood"),
            (#"^(?!.*\b(prevent|avoid)\b).*\bdehydrat\w*|\b(eyes?\b.{0,15}\bsunken|sunken( \w+)? eyes?)\b|\b(no|hasn't|hasnt|has not|not|isn't|isnt|without|zero) (\w+ ){0,2}(pee|peed|peeing|urine|urinat\w*|wet diapers?)\b.{0,12}\b(all day|all night|today|since|in (\d|\w+ hours)|for (\d|\w+ hours))"#, "dehydrated"),
            (#"\brash\b.{0,30}\b(spread\w*|purple|fast|quickly|suddenly)\b|\b(purple|spreading|sudden) (\w+ )?(rash|spots?|dots)\b|\bstiff neck\b|\bneck\b.{0,15}\bstiff\b|\b(can't|cant|cannot|won't|wont) (move|bend) (her|his) neck\b|\bmeningitis\b"#, "rash"),
        ],
    ]

    /// In her first month this has its own line, among the signs of illness.
    private static let afterTheFirstMonth: [String: [String]] = ["breathing": [limbColor]]

    private static let byTopic: [String: [String]] = [
        "breathing": [
            #"\b(not|isn't|isnt|doesn't|doesnt|stop(s|ped)?|can't|cant|cannot|couldn't|trouble|difficulty|problems?|struggl\w+|hardly|barely|no longer|hard to|hard time|labou?red)\b.{0,15}\bbreath"#,
            #"\bbreath(e|es|ing)?\b.{0,12}\b(trouble|hard|difficult\w*|stopp\w*|problems?)\b|\b(short|out) of breath\b|\bgasp|\bsuffocat|\bchok(e|es|ed|ing)\b(?! (hazard|risk))|\bstuck (in|down) (her|his) throat\b"#,
            #"\b(lips?|face|skin|mouth|tongue)\b.{0,20}\b"# + color + #"\b|\b"# + color + #"\b.{0,12}\b(lips?|face|skin|mouth|tongue)\b"#,
            #"^(?!.*\b(poop|poo|stools?|diaper|eyes?|hair|hands?|feet|foot|arms?|legs?|fingers?|toes?)\b).*\b(turn(s|ed|ing)?|went|goes|going|gone|looks?|looking|looked|she's|she is|he's|he is) ((a (bit|little)|very|really|kind of|slightly|all|so|almost) )?"# + color + #"\b(?! (toy|ball|block|book|cup|blanket|shirt|dress|hat|onesie|outfit)s?\b)"#,
        ],
        "seizure": [
            #"\bseiz(e|es|ed|ing|ure|ures)\b|\bconvuls|\b(febrile|epileptic) fits?\b"#,
            #"^(?!.*\b(sleep\w*|asleep|naps?|napping|hiccup\w*)\b).*(\b(arms?|legs?|limbs|body)\b.{0,20}\bjerk|\bjerk\w*\b.{0,20}\b(arms?|legs?|limbs|body)\b)"#,
            #"\b(jerk|twitch|shak|trembl)\w*\b.{0,30}\b(won't stop|can't stop|uncontroll\w*|rhythm\w*)|\buncontroll\w* (\w+ )?(jerk|twitch|shak|trembl)"#,
        ],
        "unresponsive": [
            #"\bunresponsive\b|\bunconscious|\bnot conscious\b|\blost consciousness\b|\b(passed|blacked|knocked) out\b|\bfaint(ed|ing|s)?\b|\b(limp|lethargic|listless)\b|(?<!\b(head|neck) (is |is still )?)\bfloppy\b(?! (head|neck|ears?|hat|bunny))"#,
            #"\b(won't|wont|will not|can't|cant|cannot|couldn't|unable to|not able to|impossible to|hard to|difficult to) (get (her|him|the baby) to |be |\w+ )?(wake|rouse|woken|roused)\b(?! (\w+ )?(up )?(at|in|during|for|to|every|until|before|by) | (me|us|her (brother|sister)|his (brother|sister))\b)|\b(doesn't|doesnt|does not|didn't|didnt) wake( up)? (when i|no matter|even)\b"#,
            #"\b(isn't|isnt|not) (\w+ )?waking( up)?(?= at all| and\b| even| no matter| properly| fully|[.,!?;]|$)"#,
            #"(\b(not|stopped|stops|no longer|barely|hardly)|n't) (\w+ )?(moving\b(?! (her|his|on|to|up|in|house|much|around)\b)|respond(s|ing)?\b(?! to (her|his) name| to (\w+ )?(sounds?|noises?|voices?|music)))"#,
        ],
        "head": [
            #"(?<!\b(weight|intake|supply|average|temperature|temp|fever|percentile|count|feeds|milk|pacifier|paci|binky|bottle|cord|stump|sleep|tooth|socks?) (just |has |have )?)\bf(ell|allen)\b"# + notAFall,
            #"\bfall(s|ing)?\b"# + notAFall + #"(?= (off|down|out of|from|over)\b)|\b(had|has|took|taken|after) (a|the|her|his) (\w+ )?(fall|tumble)\b|\btumbled\b|\broll\w* off\b|\b(she|he|baby) slipped\b"#,
            #"\b(hit|hits|hitting|bumped|bump(s|ing)? (her|his)|a (\w+ )?bump|bang\w*|bonk\w*|whack\w*|knock\w*|smack\w*|cracked (her|his)|struck|landed|fell|fall\w*|dropped)\b(?!.{0,20}\b(milestone|percentile)).{0,20}\b(head|skull|forehead)\b"#,
            #"\b(head|skull|forehead)\b.{0,20}\b(injur\w*|bumped|banged|smacked|hit(?! (\d|the \d)))\b|\binjur\w*\b.{0,10}\bhead\b|\bconcuss|\bcar (crash|accident|wreck)\b"#,
            #"\bdropped (the|my|our) (baby|daughter|son|little (girl|boy))\b|\bdropped (her|him)(?=$|[.,!?;]| off (the|my|our|a)\b| (on|onto|from|and|while|down|by|when|in|this|last|today|yesterday|accidentally|out|getting|just|earlier)\b)"#,
        ],
        "battery": [
            swallowed + #".{0,40}\bbatter(y|ies)\b"#, #"\bbatter(y|ies)\b.{0,40}"# + swallowed, #"\b(button|coin|lithium)[ -](cell )?batter"#, #"\bswallow(s|ed)? something\b"#,
        ],
        "swallowed": [
            swallowed + #".{0,40}\b(magnets?|water beads?)\b"#, #"\b(magnets?|water beads?)\b.{0,40}"# + swallowed,
            #"\b(swallow\w*|ingest\w*)\b.{0,40}"# + object, #"\b(a|an|the|some|my|our|her|his|that) (\w+ )?"# + object + #".{0,40}\b(swallow\w*|ingest\w*)\b"#, #"\bate\b.{0,12}"# + object,
            #"\bswallow(s|ed)? (something|an object|(a )?(part|piece) of (her|his|the|a) \w+)\b|\bstuck (in|down) (her|his) throat\b"#,
        ],
        "poison": [
            #"(?<!food )\bpoison\w*\b(?! (ivy|oak|sumac))|\boverdos|\bswallow(s|ed)? something\b|\b(ate|drank|eaten) something (bad|toxic|off the floor|(she|he) shouldn't|from the (floor|trash|garbage|garden|yard|cabinet))"#,
            // "I had a cigarette before she ate" is about the parent.
            #"^(?!.*\b(i|i've) (just )?(eat|ate|drink|drank|take|took|have|had)\b).*"# + swallowed + #".{0,40}"# + household,
            household + #".{0,30}(\bswallow\w*\b|\bin (her|his) mouth\b)"#, #"\bswallow(s|ed)? (\w+ ){0,2}tablets?\b"#,
            #"\b(too (much|many)|double|triple|twice the|wrong|extra) (\w+ ){0,2}(doses?|dosage|pills?|"# + medicine + #")\b"#,
            #"\b(gave|given|give)\b.{0,30}\b(doses?|"# + medicine + #")\b.{0,12}\btwice\b(?! (a|per|each|daily))|\bboth (of us )?gave\b.{0,25}\b"# + medicine + #"\b"#,
            #"\b(doses?|"# + medicine + #")\b.{0,25}\b(by mistake|by accident|too soon|too often|too many times)\b|\b(by mistake|by accident|accidentally)\b.{0,25}\b(doses?|"# + medicine + #")\b"#,
            #"\b(gave (her|him)|she|he|baby)( \w+){0,2} (my|our|adult|grown-up|(her|his) (brother|sister|twin)'s|(someone else|grandma|grandpa|mom|mommy|dad|daddy|the dog|the cat)'s) (\w+ )?(pills?|"# + medicine + #")\b"#,
            #"\bgot (into|hold of)\b.{0,25}\b"# + medicine + #"\b"#,
            #"\b(she|he|baby|who)( \w+)? (drank|ate|chewed|swallowed) (?!(all )?(her|his) )(\w+ ){0,5}"# + strong + #"\b|\b(she|he|baby)( \w+)? (drank|swallowed|sipped)\b.{0,15}\b(alcohol|wine|beer|vodka|liquor)\b"#,
            #"\b(drank|ate|emptied)\b.{0,20}\b(bottle|pack|packet|box|jar) of (\w+ )?"# + medicine + #"\b|\b(times|x) (the|her|his) (\w+ )?dose\b"#,
            #"^(?=.*\b"# + medicine + #"\b).*\bgave\b.{0,40}\binstead of (\d|half|a)"#,
        ],
        "burn": [
            #"^(?!.*\bcalorie).*\bburn(ed|t|s)?\b(?! (out|through|off|cream))|\bburning (her|his) \w+|\bscald|\belectrocut|\belectric(al)? shock\b|\bsmoke inhal|\bbreath\w* in (the |some )?smoke\b|\b(house|room|kitchen|apartment|crib) (is |was |caught )?(on )?fire\b|\bescaped (a|the) fire\b"#,
            #"\b(hot|boiling) (\w+ )?(coffee|tea|water|oil|soup|milk|stove|oven|pan|iron|radiator)\b.{0,30}\b(on (her|him)|over (her|him)|spill\w*|grabbed|touched)\b|\b(spill\w*|touched|grabbed)\b.{0,20}\b(hot|boiling|coffee|tea|stove|oven|iron)\b"#,
        ],
    ]
}
