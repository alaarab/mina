import Foundation

/// A question the way Ask reads it. It was typed with one thumb in the dark, or
/// heard by dictation, and most of it can be about something other than her.
/// Pure, so it's tested.
enum AskWords {
    /// With its apostrophes, and with the slips that hide what it is about put right.
    static func read(_ question: String) -> String {
        // Dictation and the keyboard both type a curly apostrophe.
        let text = question.replacingOccurrences(of: "\u{2019}", with: "'")
        var read = text
        for match in AskPatterns.ranges(#"[\p{L}']+"#, in: text).reversed() {
            if let meant = slips[text[match].lowercased()] { read.replaceSubrange(match, with: meant) }
        }
        return misheard.reduce(read) { AskPatterns.replacing($1.0, with: $1.1, in: $0) }
    }

    /// Without the parts that can't be about her: "I burned dinner" and "the app
    /// stopped responding" hold a warning sign's words. Only that part goes, so
    /// what else was asked still counts.
    static func aboutHer(_ question: String) -> String {
        notAboutHer.reduce(read(question)) { AskPatterns.replacing($1, with: " ", in: $0) }
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { [#"[\p{L}']+"#] + misheard.map(\.0) + notAboutHer }

    private static let slips: [String: String] = [
        "cant": "can't", "wont": "won't", "dont": "don't", "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't", "doesnt": "doesn't", "didnt": "didn't",
        "hasnt": "hasn't", "havent": "haven't", "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't",
        "shes": "she's", "hes": "he's", "im": "i'm", "ive": "i've", "theres": "there's", "whats": "what's",
        "breething": "breathing", "brething": "breathing", "breating": "breathing", "breathin": "breathing", "brathing": "breathing", "breeding": "breathing",
        "breth": "breath", "breths": "breaths", "chocking": "choking", "choaking": "choking", "chokeing": "choking", "chocked": "choked",
        "seizer": "seizure", "siezure": "seizure", "seizur": "seizure", "seazure": "seizure", "seizures": "seizures", "siezing": "seizing", "convulshion": "convulsion",
        "unconcious": "unconscious", "unconsious": "unconscious", "unconscience": "unconscious", "unresponsve": "unresponsive", "lethargik": "lethargic",
        "batery": "battery", "battry": "battery", "batterie": "battery", "swalowed": "swallowed", "swallowd": "swallowed", "swollowed": "swallowed", "swolowed": "swallowed",
        "swallowen": "swallowed", "earing": "earring", "peice": "piece", "bleding": "bleeding", "bleedin": "bleeding", "bleach's": "bleach", "bleech": "bleach",
        "poisen": "poison", "poisin": "poison", "poisened": "poisoned", "detergant": "detergent", "tylonol": "tylenol", "tylenal": "tylenol",
        "ibuprophen": "ibuprofen", "ibprofen": "ibuprofen", "medecine": "medicine", "medicin": "medicine", "paracetomol": "paracetamol",
        "feaver": "fever", "fevr": "fever", "temprature": "temperature", "temperture": "temperature", "tempature": "temperature", "tempiture": "temperature",
        "vomitting": "vomiting", "vommiting": "vomiting", "vomitted": "vomited", "diarreah": "diarrhea", "diarhea": "diarrhea", "diarrea": "diarrhea",
        "anafilactic": "anaphylactic", "anaphalactic": "anaphylactic", "anafilaxis": "anaphylaxis", "anaphalaxis": "anaphylaxis", "alergic": "allergic", "allergick": "allergic", "alergy": "allergy",
        "jaundis": "jaundice", "jaundace": "jaundice", "jondice": "jaundice", "yello": "yellow", "purpel": "purple", "blu": "blue", "puss": "pus", "noggen": "noggin",
        "h2o": "water", "electricuted": "electrocuted",
        "cryign": "crying", "cryng": "crying", "crieing": "crying", "teathing": "teething", "teeting": "teething", "theething": "teething",
        "constapated": "constipated", "constipted": "constipated", "constipaited": "constipated", "constapation": "constipation", "constipaton": "constipation",
        "tantrems": "tantrums", "tantrams": "tantrums", "tanturms": "tantrums", "tantrem": "tantrum", "bitting": "biting", "hiting": "hitting",
        "vacine": "vaccine", "vacines": "vaccines", "vaccene": "vaccine", "vaccenes": "vaccines", "vacination": "vaccination",
        "diper": "diaper", "dipaer": "diaper", "daiper": "diaper", "craddle": "cradle", "cradel": "cradle", "suncreen": "sunscreen", "sunscren": "sunscreen",
        "stufy": "stuffy", "coff": "cough", "coffing": "coughing", "coughin": "coughing", "vegtables": "vegetables", "vegatables": "vegetables", "vegies": "veggies",
        "poty": "potty", "traning": "training",
        "diahrea": "diarrhea", "diahrrea": "diarrhea", "diarrhoea": "diarrhea", "diarreha": "diarrhea", "diarrhia": "diarrhea", "pedialite": "pedialyte", "pedialight": "pedialyte",
        "thermomiter": "thermometer", "thermometor": "thermometer", "termometer": "thermometer", "thermomoter": "thermometer",
        "pacifer": "pacifier", "pacifire": "pacifier", "pacifyer": "pacifier", "passifier": "pacifier", "pasifier": "pacifier", "binkey": "binky",
        "swolen": "swollen", "swollan": "swollen", "conjunctivitus": "conjunctivitis", "thursh": "thrush", "thrsh": "thrush", "pathces": "patches", "pacthes": "patches", "toungue": "tongue", "tounge": "tongue",
        "teath": "teeth", "terrers": "terrors", "terors": "terrors", "nightmair": "nightmare", "nightmairs": "nightmares", "daycre": "daycare", "dacare": "daycare", "jucie": "juice", "juce": "juice", "watr": "water",
        "scrached": "scratched", "scatched": "scratched", "biten": "bitten", "fingr": "finger", "figner": "finger", "fingur": "finger", "fingrs": "fingers", "figners": "fingers",
        "slamed": "slammed", "wieght": "weight", "weigth": "weight", "wight": "weight", "nsoe": "nose", "limpping": "limping", "eey": "eye", "elbo": "elbow",
        "heda": "head", "haed": "head", "fontanell": "fontanel", "helmit": "helmet",
        "seperation": "separation", "separtion": "separation", "anxeity": "anxiety", "anxitey": "anxiety", "clingey": "clingy", "visiters": "visitors", "visters": "visitors", "visitros": "visitors",
    ]

    /// Words that are right by themselves and only wrong where they stand.
    private static let misheard: [(String, String)] = [
        (#"\b(f(e|a)ll(s|en)?|roll(s|ed)?|slid|slipped|tumbled|came|jumped|climbed|knocked) of (the|a|my|our|her|his)\b"#, "$1 off $5"),
        (#"\b(turn\w*|went|goes|going|gone|is|she's|he's|looks?|lips?|face) blew\b"#, "$1 blue"),
        (#"\bsees? ing\b"#, "seizing"),
        // Said of the loudest screams, and it had the lines on blood.
        (#"\bbloody murder\b"#, "loudly"),
        (#"\bscold(ed|s)? ((her|his) (\w+ )?(hands?|arms?|legs?|foot|feet|fingers?|mouth|tongue|chest|tummy|face|skin)|(by|with|from|on) (\w+ )?(\w+ )?(water|tea|coffee|kettle|soup|bath|steam))\b"#, "scalded $2"),
    ]

    private static let notAboutHer: [String] = [
        // The parent.
        #"\bi('ve| have)?( just| accidentally| also)? (hit|bumped|banged|burn(ed|t)|cut|scalded|broke|hurt) my (own |left |right |whole )?(head|hand|arm|finger|thumb|foot|toe|leg|knee|elbow|back|face|lip|tongue|wrist|nose|eye|shin|mouth)s?\b"#,
        #"\b(i|we|(her|his) dad|(her|his) mom|my (husband|wife|partner|mom|mum|dad))('ve| have)?( just| accidentally| also)? burn(ed|t) (the |my |our |his |her )?(dinner|lunch|breakfast|food|toast|rice|pizza|cookies|cake)\b"#,
        #"\bi( \w+)? (fell|slipped|tripped)\b[^.,!?;]{0,30}\b(pregnant|pregnancy)\b"#,
        #"\bi (can't|cannot|can hardly) breathe( well)? (through|out of) my nose\b"#,
        #"\bi('ve| have)?( just| accidentally| also)? (took|take|taken|had|drank|ate)\b(?:(?!\b(she|he|her|him|baby|and)\b)[^.,!?;]){0,25}\bmy (own )?(vitamins?|medicine|medication|meds|pills?|iron|antibiotics|prenatals?)\b"#,
        #"\bmy (husband|wife|partner|mom|mum|dad|mother|father|boyfriend|girlfriend)('s| is| was| has)?( just)? (passed|knocked) out\b"#,
        #"\bmy (nipples?|breasts?|boobs?|stitches|c-?section|scar|incision|period)( \w+){0,3} (bleed\w*|burn\w*|swollen|blue|purple|white|blister\w*)\b|\bburning( \w+)? (when|while|during)( i'm)? (nursing|breastfeeding|pumping|let-?down)\b"#,
        #"\b(i|you|we)( \w+)? burn( \w+)? (breastfeeding|nursing|pumping)\b|\bcalories\b[^.,!?;]{0,15}\bburn(ed|t|s)?\b"#,
        // Things.
        #"\b(app|screen|phone|widget|watch|siri|ipad|camera|monitor|sound machine|pump)\b( (just|has|is|suddenly|keeps|also|widget|app|screen))* (stopped|isn't|is not|not|won't|doesn't|quit) (respond|work|load|open|wak|charg|turn)\w*( up| on)?\b"#,
        #"\b(bandage|band-?aid|plaster|dressing|sock|shoe|hat|bib|label|sticker|clip|bow|pacifier|paci|binky|bottle|cup|spoon|blanket|toy|monitor|phone|sensor|scab|tooth|nail)s?( \w+)? (fell|falls|falling|came|keeps falling|dropped)( off| out| down)?\b(?! ((right |straight )?(on|onto|in|into|over)|and hit|hit) (her|his|him|the baby|baby))"#,
        #"\b(weight|intake|supply|average|feeds|naps|count|percentile|numbers?|total)( (just|has|have|had|really))? (fell|fall|falls|fallen|dropped)\b|\b(did|does|will|can) (her|his|my) (weight|supply|intake|percentile)( \w+)? (fall|drop)\b"#,
        #"\bfall (clothes|outfits?|weather|season|colou?rs|photos?|jacket|coat|schedule)\b|\b(this|last|next|in the|since|by|until) fall\b"#,
        #"\b(slip(s|ped)?|fell|falls|wriggle[sd]?|gets?|got|breaks?|broke) out of (the|her|his) (swaddle|sleep ?sack|socks?|shoes?|mittens?|bib|onesie|diaper)\b"#,
        #"\broll\w* off (the|her|his|a) (\w+ )?(mat|playmat|blanket|rug|pillow)\b"#,
        #"\b(room|bath ?water|bath|water|milk|bottle|formula|nursery|fridge|freezer|outside|oven|weather)( \w+)? temp(erature)?s?\b|\btemp(erature)?s?( (of|for|in|should|is|the|a|her|my))+ (room|bath ?water|bath|water|milk|bottle|formula|nursery|fridge|freezer|outside|weather)\b"#,
        // Ordinary with her.
        #"\bchok(ing|e) (hazard|risk)s?\b|\bso (that )?(she|he|it|they|baby) (doesn't|does not|won't|can't) choke\b|\b(avoid|prevent|worr\w+ about|afraid of|scared of) chok(ing|e)\b"#,
        #"\bbreathable\b|\bbreath\w*( \w+)? (fast|hard|quick\w*|heav\w*) when (she's |he's |she is |he is )?(excited|happy|laughing|playing)\b|\b(hold(s|ing)?|held) (her|his) breath when (i|we)\b"#,
        #"\bgrunt\w*( \w+){0,2} (when|while|before) (she|he|she's|he's)?( is)? ?(poop|push|strain)\w*"#,
        #"\bfeels? (\w+ )?warm (after|from) (her|his|a|the) (\w+ )?(nap|bath|walk|sleep|feed|car ride|cuddle)\b"#,
        #"\beyes?\b[^.,!?;]{0,25}\b(stay|be|become|remain|end up) (blue|gr[ae]y)\b|\b(blue|gr[ae]y) eyes\b|\b(in|wear\w*|wore|loves?|likes?) (\w+ )?(blue|purple|gr[ae]y)\b(?! (spots?|marks?|patch\w*|splotch\w*|blotch\w*|dots|bruis\w*))"#,
        #"\bsick of\b|\bjerk\w* in (her|his) sleep\b|\b(no|without a|without any) reaction\b"#,
    ]
}
