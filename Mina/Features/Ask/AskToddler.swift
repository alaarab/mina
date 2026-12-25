import Foundation

/// What a child of one or two does on an ordinary day, said in the words of a warning sign: she refuses her nap, barely
/// ate dinner, screams when the TV goes off. A parent who types that had the lines on a child who can't be woken.
///
/// Only that part goes, as in `AskWords.aboutHer`: a fever in the same sentence still counts, and so does "she won't eat". Whom
/// to call if a parent is worried stays as well. Under a year all of it is a sign. Pure, so it's tested.
enum AskToddler {
    /// For the Guide's lines on when to get help.
    static func withoutTheOrdinary(_ asked: String, stage: GuideStage?) -> String {
        guard let stage, stage.ageDays.lowerBound >= 365 else { return asked }
        return ordinary.reduce(isMoreThanPicky(asked) ? asked : withoutDinner(asked)) { AskPatterns.replacing($1, with: " ", in: $0) }
    }

    /// "She hasn't eaten dinner for three days and is losing weight": that being picky is normal is no answer to it.
    static func isMoreThanPicky(_ asked: String) -> Bool {
        let rest = withoutDinner(asked)
        return rest != asked && (AskPatterns.matches(notWell, in: rest) || AskDevelopment.mayBeUnwell(rest))
    }

    private static func withoutDinner(_ asked: String) -> String { pickyOnly.reduce(asked) { AskPatterns.replacing($1, with: " ", in: $0) } }

    /// "She bangs her head when she's mad", and that's all of it: a habit, and what to do about it is under tantrums. The
    /// card on a hit to the head stays above that.
    static let bangsHerHead = #"^[^.!?;]*\b(bangs?|hits|bumps|knocks|smacks|slams|banging|hitting|knocking|smacking|slamming) (her|his) (own )?(head|forehead)\b[^.!?;]{0,40}\b(when(ever)?|every time|each time|if|because) ((she|he|she's|he's|i|we)\b[^.!?;]{0,20}\b)?(mad|angry|upset|frustrated|cranky|tantrums?|fits?|say no|told no|doesn't get)\b(\W+(what|why|how|is|should|do)\b[^.!?;]*)?\W*$"#

    /// Why a child of two screams, and what can be done about it.
    static let toldNo = #"\b(scream|shriek|yell)\w*( \w+)? (when(ever)?|every time|each time|as soon as|because|if) ((i|we|mom|mommy|dad|daddy) ((say|said) no|(tell|told) (her|him) no|turn(ed)? off|turn(ed)? the \w+ off|(take|took) (it|that|her \w+|his \w+|the \w+) away|(won't|don't|didn't) let (her|him))|(she|he) ((doesn't|didn't|can't|couldn't) (get|have)|(is|was|gets) told no|hears no|(has|had) to (stop|share|leave)))\b"#

    /// Every pattern here, to have them ready before the first question.
    static var patterns: [String] { pickyOnly + ordinary + [notWell, bangsHerHead, toldNo] }

    /// "Refuses her nap and her milk", "barely ate dinner or drank": there the word is for both.
    private static let alone = #"(?!( \w+)?( or| nor| and (her|his|any|the|to|milk|water|food|drink\w*|eat\w*|bottles?)|\s*,\s*(\w+ )?(bottles?|milk|food|water|drinks?|drinking|eating|meals?|breakfast|lunch|dinner|supper))\b)"#
    private static let meal = "(breakfast|lunch|dinner|supper)"

    /// With one of these beside it, a dinner she barely ate is no evening like any other: "and she's so sleepy", "for three days".
    private static let notWell = #"\b(sleepy|tired|exhausted|weak|sick(?! of)|ill|unwell|pale|hot|warm|drool\w*|pain\w*|hurt\w*|sore|throat|mouth|swallow\w*|tummy|stomach|belly|days|week|weeks|since|lost|losing|weight|weird|strange|odd|off|wrong|funny|different(ly)?|quiet|cranky|fuss\w*|herself|himself|cr(y|ies|ying)|cough\w*|worr\w*|scared|won't|can't|cannot|hasn't|not|no(?! matter)|nothing|less)\b"#

    private static let pickyOnly = [
        // What follows "but" has to be food: "she won't eat anything but she has a fever".
        #"\b(won't|will not|doesn't|does not|isn't|not|never|refus(e|es|ing|ed) to) (\w+ )?(eat|eats|eating|try|touch) (anything|any food|a thing)( at all)? (but|except( for)?|other than|besides)\b(?! (she|he|she's|he's|it|it's|i|i'm|i've|we|the|there|there's|her|his|has|had|is|was|will|won't|can't|isn't|doesn't|hasn't|didn't|not|no|now|today|also|then|just|still|a|got|gets|feels?|seems?|looks?|acts?|acting|keeps?|cr(y|ies|ying)|vomit\w*|thr(ow|ew)\w*|puk\w*|fever\w*|cough\w*|sleep\w*|lies|lays|lying|sits|drinks?|drinking|drank|pees?|peeing|plays?|playing|otherwise|wants?)\b)"#,
        #"\b(won't|will not|doesn't|does not|never|refus(e|es|ing|ed) to) (\w+ )?(eat|eats|try|touch) ((anything|what|whatever|the food|the things) )(that )?(i|we|dad|daddy|mom|mommy) (make|makes|made|cook|cooks|cooked)\b"# + alone,
        #"\b(barely|hardly|didn't|doesn't|won't|hasn't|not|never) (\w+ )?(eat|eats|eating|ate|eaten|touch|touched|finish|finished|want|wants) ((any|much|all|some|a bite|of|her|his|the|tonight's) )*"# + meal + "( (or|and) " + meal + #")?\b(?! "# + meal + ")" + alone,
    ]

    private static let ordinary = [
        #"\brefus(e|es|ed|ing) ((to )?(take )?((a|any|her|his|the|all) )*(\w+ )?(naps?|nap ?time|bed ?time)|to (go to (bed|sleep)|share|leave|listen|clean up|say (please|sorry|hi|hello|thank you)|get (dressed|changed)|get (in|into|out of) (the|her|his) (car|car ?seat|stroller|bath|tub|bed)|wear (\w+ )?\w+|put on (\w+ )?\w+|brush (her|his) (teeth|hair)|hold (my|our) hand|sit (on the (potty|toilet)|in (her|his|the) (car ?seat|high ?chair|stroller)|at the table|still)|(use|poop (on|in)|go (on|to)|pee (on|in)) the (potty|toilet))|(the|her|his) (potty|bath|car ?seat|stroller|crib))\b"# + alone,
        toldNo,
        #"\bscream\w*( \w+)? (when(ever)?|every time|each time|as soon as|because) (i|we|mom|mommy|dad|daddy) (leaves?|left|go(es)? to work|walks? (away|out)|drops? (her|him|\w+)( off)?|dropped (her|him)( off)?)\b"#,
        #"\b(scream|cry|hissy|temper)(ing)? fits?\b"#,
    ]
}
