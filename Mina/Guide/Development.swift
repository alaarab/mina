import Foundation

/// How she learns and grows: what most children do by each checkup age, ways to
/// play that help, and what the research behind them found. Plain data, like
/// `Guidance`. The milestones are the CDC's, from the paper that set them
/// (Zubler et al., Pediatrics 2022). The ideas come from the sources the notes
/// link to, or practice something on the same list. Check a source before
/// changing a number or a claim here.
enum Development {
    // MARK: Values

    enum Area: String, CaseIterable, Identifiable {
        case social, language, thinking, movement
        var id: String { rawValue }
        var title: String {
            switch self {
            case .social: return "With people"
            case .language: return "Sounds & words"
            case .thinking: return "Exploring"
            case .movement: return "Moving"
            }
        }
        var symbol: String {
            switch self {
            case .social: return "face.smiling"
            case .language: return "bubble.left.and.bubble.right.fill"
            case .thinking: return "lightbulb.fill"
            case .movement: return "figure.walk"
            }
        }
    }

    struct Checklist: Identifiable {
        let month: Int
        /// "4 months", "2 years": reads after "by".
        let age: String
        let milestones: [(area: Area, items: [String])]
        let ideas: [String]
        var id: Int { month }

        /// What a ticked milestone is saved as. The Guide's own lists use the
        /// same words, so ticking one there ticks it here. Rewording one loses
        /// the dates parents already saved under it.
        func label(_ item: String) -> String { "By \(age): \(item)." }
    }

    /// How far a finding can be trusted, in words a tired parent can use.
    enum Evidence: String {
        case advice = "Expert advice"
        case linked = "A link, not proof"
        case trial = "Tested in a trial"
    }

    struct Note: Identifiable {
        let id: String
        let title: String
        /// The checklists it is shown with.
        let months: ClosedRange<Int>
        let evidence: Evidence
        let found: String
        let howSure: String
        var tryThis: String
        let sources: [(title: String, url: String)]
        /// Phone numbers in `tryThis`, to tap.
        var calls: [(title: String, url: String)] = []
    }

    // MARK: Lookup

    /// The checklist she is in now: the next one due, and the one for her exact
    /// age through the month she reaches it, which is when its checkup falls.
    static func checklist(birthDate: Date?, on date: Date = .now, calendar: Calendar = .current) -> Checklist {
        guard let birthDate else { return checklists[0] }
        let birth = calendar.startOfDay(for: birthDate), today = calendar.startOfDay(for: date)
        let months = calendar.dateComponents([.month], from: birth, to: today).month ?? 0
        return checklists.first { $0.month >= months } ?? checklists[checklists.count - 1]
    }

    static func notes(month: Int) -> [Note] { notes.filter { $0.months.contains(month) } }

    /// Tummy time matters until she gets around by herself.
    static func showsTummyTime(month: Int) -> Bool { month <= 6 }
    /// The "tummy" note's figures and sources, for the chart in Trends.
    static let tummyTimeMinutes = 15...30
    static let aboutTummyTimeMinutes = "The shaded band is the \(tummyTimeMinutes.lowerBound)–\(tummyTimeMinutes.upperBound) minutes a day the AAP suggests working up to by 7 weeks. The World Health Organization suggests at least 30 minutes, until she can move around."

    // MARK: Words around the lists

    static let aboutMilestones = "At least three in four children do these by this age. It's a way to start a conversation, not a test. If she was born early, count from her due date until she's 2."
    /// The list for 4 months opens at 3 months, so this can't say "not yet":
    /// she may have weeks to go.
    static let ifNotYet = "If she reaches this age without doing one of these, or stops doing something she could, tell her clinician now rather than waiting, and ask about developmental screening."
    static let milestoneSource = (title: "CDC: milestones by age", url: "https://www.cdc.gov/act-early/milestones/index.html")
    static let milestonePaper = (title: "How the CDC's milestones were chosen (2022)", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9680195/")

    // MARK: Checklists

    static let checklists: [Checklist] = [
        Checklist(
            month: 2, age: "2 months",
            milestones: [
                (.social, ["calms down when you talk to her or pick her up", "looks at your face", "seems happy to see you when you walk up to her", "smiles when you talk to her or smile at her"]),
                (.language, ["makes sounds other than crying", "reacts to loud sounds"]),
                (.thinking, ["watches you as you move", "looks at a toy for several seconds"]),
                (.movement, ["holds her head up on her tummy", "moves both arms and both legs", "opens her hands briefly"]),
            ],
            ideas: [
                "Answer her looks, sounds and cries with your face, your voice or a cuddle. Then wait: the next turn is hers.",
                "Smile back when she smiles. It teaches her that she can get your attention.",
                "Start tummy time the day she comes home: 3–5 minutes, two or three times a day, awake and watched. Work up to 15–30 minutes a day by 7 weeks.",
                "If she dislikes her tummy, lean back while you're wide awake and lay her on your chest, so she lifts her head to see you. If you feel sleepy, put her down on her back in her crib.",
                "Read aloud with her in your arms. The AAP suggests starting at birth.",
            ]
        ),
        Checklist(
            month: 4, age: "4 months",
            milestones: [
                (.social, ["smiles on her own to get your attention", "chuckles when you try to make her laugh", "looks at you, moves or makes sounds to keep your attention"]),
                (.language, ["makes sounds like “oooo” and “aahh”", "makes sounds back when you talk to her", "turns her head toward your voice"]),
                (.thinking, ["opens her mouth for the breast or bottle when she's hungry", "looks at her hands with interest"]),
                (.movement, ["holds her head steady when you hold her", "holds a toy you put in her hand", "swings her arm at toys", "brings her hands to her mouth", "pushes up on her forearms on her tummy"]),
            ],
            ideas: [
                "Copy her coos and babbles, and hold a conversation with her sounds.",
                "Put toys in a circle around her at tummy time. Reaching each way builds the muscles for rolling and crawling.",
                "Show her a brightly colored toy, and let her bring safe things to her mouth to explore.",
                "Change her position through the day so she sees the world from different angles.",
                "Read together every day and talk about the pictures.",
            ]
        ),
        Checklist(
            month: 6, age: "6 months",
            milestones: [
                (.social, ["knows familiar people", "likes to look at herself in a mirror", "laughs"]),
                (.language, ["takes turns making sounds with you", "blows raspberries", "squeals"]),
                (.thinking, ["puts things in her mouth to explore them", "reaches for a wanted toy", "closes her lips when she doesn't want more food"]),
                (.movement, ["rolls from her tummy to her back", "pushes up with straight arms on her tummy", "supports sitting by leaning on her hands"]),
            ],
            ideas: [
                "Put a few toys within reach so she can choose one and explore it.",
                "Let her drop a toy and watch it fall. She's learning that what she does makes things happen.",
                "At tummy time, sit or put a toy just out of reach so she stretches for it.",
                "Say the name of what she's looking at, then wait for her to answer in her own way.",
                // "If your baby falls asleep in a car seat, stroller, swing, infant carrier or sling, you should move them to a firm sleep surface on their back as soon as possible."
                "Keep each stretch in a seat, swing or stroller under an hour, then give her the floor. If she falls asleep in one, move her to her crib, on her back.",
            ]
        ),
        Checklist(
            month: 9, age: "9 months",
            milestones: [
                (.social, ["is shy, clingy or fearful around strangers", "shows several expressions, like happy, sad, angry and surprised", "looks toward you when called by name", "reacts when you leave", "smiles or laughs at peekaboo"]),
                (.language, ["makes sounds like “mamamama” and “babababa”", "lifts her arms to be picked up"]),
                (.thinking, ["looks for something she dropped out of sight", "bangs two things together"]),
                (.movement, ["gets to a sitting position by herself", "sits with no support", "rakes food toward herself with her fingers", "moves an object between her hands"]),
            ],
            ideas: [
                "Play peekaboo, and hide a toy under a blanket for her to find. She's learning that things still exist when she can't see them.",
                "Give her safe floor space, near something steady she can pull up on.",
                "Go outside: let her feel the grass and watch bubbles.",
                "Say what she's seeing, doing or feeling, then give her time to reply.",
                "Tell her what to do rather than what not to: “time to sit” instead of “don't stand”.",
            ]
        ),
        Checklist(
            month: 12, age: "1 year",
            milestones: [
                (.social, ["plays games with you, like pat-a-cake"]),
                (.language, ["waves goodbye", "calls a parent “mama”, “dada” or another special name", "understands “no”, pausing or stopping when you say it"]),
                (.thinking, ["puts something in a container, like a block in a cup", "looks for things she sees you hide"]),
                (.movement, ["pulls herself up to stand", "walks while holding furniture", "drinks from an open cup as you hold it", "picks up small bits of food between thumb and finger"]),
            ],
            ideas: [
                "Name what she looks at or reaches for, then wait for a sound, a look or a wave back.",
                "Hide a toy while she watches and let her find it.",
                "Let her practice feeding herself, and drinking a little water from an open cup. Expect spills.",
                "Read together every day, and let her turn the pages.",
                "Give her plenty of floor time to crawl, pull up and cruise.",
            ]
        ),
        Checklist(
            month: 15, age: "15 months",
            milestones: [
                (.social, ["copies other children while playing", "shows you something she likes", "claps when she's excited", "hugs a stuffed animal or other toy", "shows you affection with hugs, cuddles or kisses"]),
                (.language, ["tries to say one or two words besides “mama” and “dada”", "looks at a familiar object when you name it", "follows a direction given with a gesture and words", "points to ask for something or to get help"]),
                (.thinking, ["tries to use things the right way, like a cup or a book", "stacks at least two small objects"]),
                (.movement, ["takes a few steps on her own", "feeds herself some food with her fingers"]),
            ],
            ideas: [
                "Let her play with blocks, empty containers and wooden spoons. Simple things teach her how the world works.",
                "When she points, say the word: “Yes, a dog!” Then wait for her turn.",
                "Sing songs with rhythm and move to the beat together.",
                "Give her at least three hours of moving around, spread over the day: walking, climbing, dancing.",
            ]
        ),
        Checklist(
            month: 18, age: "18 months",
            milestones: [
                (.social, ["moves away from you but checks you're close by", "points to show you something interesting", "puts her hands out for you to wash them", "looks at a few pages of a book with you", "helps you dress her by pushing an arm through a sleeve or lifting a foot"]),
                (.language, ["tries to say three or more words besides “mama” and “dada”", "follows a one-step direction without a gesture"]),
                (.thinking, ["copies you doing chores, like sweeping", "plays with toys in a simple way, like pushing a toy car"]),
                (.movement, ["walks without holding on to anyone or anything", "scribbles", "drinks from an open cup, with some spills", "feeds herself with her fingers", "tries to use a spoon", "climbs on and off a couch or chair without help"]),
            ],
            ideas: [
                "Talk in turns: say something, then wait for a word, a sound or a point before you go on.",
                "Let her help with chores: sweeping, wiping, putting things in a box.",
                "Pretend together: drink from an empty cup, feed a doll.",
                "Offer shape sorters and simple puzzles, and let her lead.",
                "Try a playdate, with a parent watching.",
            ]
        ),
        Checklist(
            month: 24, age: "2 years",
            milestones: [
                (.social, ["notices when someone is hurt or upset", "looks at your face to see how to react to something new"]),
                (.language, ["points to things in a book when you ask", "combines at least two words", "points to at least two body parts when you ask", "uses gestures like blowing a kiss or nodding yes"]),
                (.thinking, ["holds something in one hand while using the other", "tries switches, knobs or buttons on a toy", "plays with more than one toy at a time"]),
                (.movement, ["kicks a ball", "runs", "walks up a few stairs, with or without help", "eats using a spoon"]),
            ],
            ideas: [
                "Notice what interests her, put it into words, and wait for hers.",
                "Read stories and act them out together afterward.",
                "Spend 15 minutes a day on one-to-one play where she chooses.",
                "Practice moves together: kicking, jumping, standing on one leg.",
                "Give her time with other children, even if they only play side by side.",
            ]
        ),
        Checklist(
            month: 30, age: "30 months",
            milestones: [
                (.social, ["plays next to other children and sometimes with them", "shows you what she can do, like saying “Look at me!”", "follows simple routines when told, like clean-up time"]),
                (.language, ["says about 50 words", "says two or more words with an action word, like “Doggie run”", "names things in a book when you point and ask", "says words like “I”, “me” or “we”"]),
                (.thinking, ["uses objects for pretend play", "solves simple problems, like standing on a stool to reach", "follows an instruction with two steps", "shows she knows at least one color"]),
                (.movement, ["twists things, like doorknobs or lids", "takes some clothes off by herself", "jumps with both feet leaving the ground", "turns book pages one at a time"]),
            ],
            ideas: [
                "Ask what might happen next in a story.",
                "Play make-believe with whatever is around the house, and let her decide the plot.",
                "Turn tidying up into a two-step game: “Pick up the block, then put it in the box.”",
                "Sing, dance and draw together.",
            ]
        ),
        Checklist(
            month: 36, age: "3 years",
            milestones: [
                (.social, ["calms down within 10 minutes after you leave her", "notices other children and joins them to play"]),
                (.language, ["talks with you in at least two back-and-forth exchanges", "asks who, what, where or why", "says what's happening in a picture when asked", "says her first name when asked", "talks well enough for others to understand most of the time"]),
                (.thinking, ["draws a circle when you show her how", "avoids touching hot things when you warn her"]),
                (.movement, ["strings large beads or macaroni together", "puts on some clothes by herself", "uses a fork"]),
            ],
            ideas: [
                "Answer her questions, and ask some back: who, what, where and why.",
                "Offer paper, crayons and time. Draw a circle and let her try.",
                "Let her put on her own coat or pants, even when it's slower.",
                "Give her room to run, climb and jump every day, outside when you can.",
            ]
        ),
    ]

    // MARK: Research

    static let notes: [Note] = [
        Note(
            id: "parents", title: "Looking after you helps her", months: 0...12, evidence: .advice,
            found: "The AAP calls a parent's health essential to a baby's health, growth and development. About 1 in 8 people who give birth develop postpartum depression, and so do 7–9% of new fathers. It rarely goes away on its own.",
            howSure: "Estimates vary from study to study, but it's common in both parents.",
            tryThis: "If low mood or worry won't lift, tell your doctor or her pediatrician. In the US, the National Maternal Mental Health Hotline is free and open day and night, for new parents and their loved ones: call or text 1-833-852-6262. If you might hurt yourself or her, call 911, or call or text 988, right away.",
            sources: [("National Maternal Mental Health Hotline", "https://mchb.hrsa.gov/programs-impact/national-maternal-mental-health-hotline"),
                      ("AAP: depression during and after pregnancy", "https://www.healthychildren.org/English/ages-stages/prenatal/delivery-beyond/Pages/Understanding-Motherhood-and-Mood-Baby-Blues-and-Beyond.aspx"),
                      ("AAP: depression in partners", "https://www.healthychildren.org/English/ages-stages/prenatal/delivery-beyond/Pages/dads-can-get-postpartum-depression-too.aspx")],
            calls: [("Call the hotline: 1-833-852-6262", "tel:18338526262"), ("Text the hotline", "sms:18338526262"), ("In a crisis, call 988", "tel:988")]
        ),
        Note(
            id: "talk", title: "Talk in turns", months: 0...36, evidence: .linked,
            found: "When she babbles, points or cries and you answer, that exchange helps build connections in her brain, according to Harvard's Center on the Developing Child. In one study, toddlers who had more back-and-forth talk at 18–24 months scored higher on language and thinking tests at ages 9–14.",
            howSure: "Not very. That link came from 44 children, and the study found no clear link at younger or older ages. It watched families without changing anything, so it can't show that talking caused the higher scores. All of them spoke only English. It was paid for by the foundation that makes the recorder it used, and three of its authors work there.",
            tryThis: "Notice what has her attention, name it, and wait. A sound, a look or a wave counts as her turn.",
            sources: [("Harvard: serve and return", "https://developingchild.harvard.edu/key-concept/serve-and-return/"),
                      ("Gilkerson et al., Pediatrics 2018", "https://pmc.ncbi.nlm.nih.gov/articles/PMC6192025/")]
        ),
        Note(
            id: "parentese", title: "Use a sing-song voice", months: 0...18, evidence: .trial,
            found: "Speaking slowly, in a higher voice with stretched-out sounds, is called parentese. In a trial with 71 families, some parents were coached on using it and on taking turns, when their babies were 6, 10 and 14 months old. They did more of both, and their babies were saying more words at 18 months.",
            howSure: "It was a small trial, in homes where only English was spoken. The coaching covered more than the voice, so the voice alone may not be what helped.",
            tryThis: "Slow down, let your voice rise and fall, and pause so she can answer.",
            sources: [("Ferjan Ramírez et al., PNAS 2020", "https://pmc.ncbi.nlm.nih.gov/articles/PMC7035517/")]
        ),
        Note(
            id: "reading", title: "Read together from birth", months: 0...36, evidence: .advice,
            found: "The American Academy of Pediatrics recommends reading together from birth. It says this strengthens your bond and supports her language, learning and social skills. It prefers print books to screens, because you talk more over them.",
            howSure: "This is AAP policy from 2024, based on its own review of the research.",
            tryThis: "Make a book part of bedtime. Talk about the pictures; you don't have to finish the story.",
            sources: [("AAP: shared reading from infancy", "https://www.healthychildren.org/English/news/Pages/beyond-literacy-shared-reading-starting-in-infancy-offers-lifelong-benefits.aspx")]
        ),
        Note(
            id: "tummy", title: "Tummy time builds strength", months: 0...6, evidence: .advice,
            found: "Time on her tummy helps her build the muscles she needs to roll, scoot and crawl, says the AAP, and lets her see the world at eye level. It suggests working up to 15–30 minutes a day by 7 weeks. The World Health Organization suggests at least 30 minutes, spread over the day, until she can move around.",
            howSure: "This is advice from child health experts. The two groups give different amounts, so treat them as something to work toward, not a dose.",
            tryThis: "After a diaper change or a nap is a good moment. She should always be awake, with someone watching. For sleep, she goes on her back. If she was born early, or has reflux disease or other health needs, ask her clinician about tummy time first.",
            sources: [("AAP: back to sleep, tummy to play", "https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/back-to-sleep-tummy-to-play.aspx"),
                      ("AAP: tummy time activities", "https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/The-Importance-of-Tummy-Time.aspx"),
                      ("WHO: activity, sitting and sleep under 5", "https://www.who.int/news/item/24-04-2019-to-grow-up-healthy-children-need-to-sit-less-and-play-more")]
        ),
        Note(
            id: "movement", title: "Give her room to move", months: 6...36, evidence: .advice,
            found: "The World Health Organization suggests floor play several times a day in the first year, and at least three hours of all kinds of movement a day from age 1. It also suggests no more than an hour at a time strapped into a stroller, high chair or carrier.",
            howSure: "This is guidance from a WHO expert panel.",
            tryThis: "Break up long stretches in a seat with a few minutes on the floor.",
            sources: [("WHO: activity, sitting and sleep under 5", "https://www.who.int/news/item/24-04-2019-to-grow-up-healthy-children-need-to-sit-less-and-play-more")]
        ),
        Note(
            id: "play", title: "Play is how she learns", months: 0...36, evidence: .advice,
            found: "The AAP says play builds thinking, language and social skills, and helps protect children from stress. Blocks, containers and wooden spoons do the job. It's your attention that matters, not the gadget.",
            howSure: "This is AAP guidance, from a 2018 clinical report.",
            tryThis: "Follow her lead. If she's interested, it's working.",
            sources: [("AAP: the power of play", "https://www.healthychildren.org/English/family-life/power-of-play/Pages/the-power-of-play-how-fun-and-games-help-children-thrive.aspx")]
        ),
        Note(
            id: "screens", title: "Screens can wait", months: 0...36, evidence: .advice,
            found: "The World Health Organization recommends no screen time before age 2, and at most an hour a day at 2. The AAP makes an exception for video calls, and suggests at most an hour a day after 18 months. Up to about 18 months, babies struggle to use what they see on a screen in real life.",
            howSure: "This is expert advice, and the two groups differ a little on ages.",
            tryThis: "Video calls with family are fine. If something is on, watch it with her and talk about it. Turn the TV off when nobody's watching.",
            sources: [("AAP: screens and toddlers", "https://www.aap.org/en/patient-care/media-and-children/center-of-excellence-on-social-media-and-youth-mental-health/qa-portal/qa-portal-library/qa-portal-library-questions/discussing-screen-time-with-parents/"),
                      ("WHO: activity, sitting and sleep under 5", "https://www.who.int/news/item/24-04-2019-to-grow-up-healthy-children-need-to-sit-less-and-play-more")]
        ),
        Note(
            id: "allergens", title: "Don't put off peanut and egg", months: 4...12, evidence: .trial,
            found: "A trial followed 640 babies with severe eczema, egg allergy or both. Among those with a negative skin test, 1.9% of those assigned to eat peanut regularly were allergic at age 5, against 13.7% of those assigned to avoid it. The AAP says waiting longer can raise the chance of an allergy.",
            howSure: "The trial was large, but only included babies at high risk. For other babies, this is expert advice.",
            tryThis: "Wait until she's ready for solids, usually around 6 months, and has managed a few first foods. Then thin a little smooth peanut butter into cereal, fruit or yogurt. Never give whole nuts. Offer one new food at a time, at least a day apart. If she gets a rash, vomiting or diarrhea, stop that food and call her clinician. Trouble breathing needs urgent medical help. If she has severe eczema or has ever reacted to a food, ask her clinician first, ideally by the 4-month visit.",
            sources: [("AAP: when to introduce allergens", "https://www.healthychildren.org/English/healthy-living/nutrition/Pages/when-to-introduce-egg-peanut-butter-and-other-common-food-allergens-to-your-baby-food-allergy-prevention-tips.aspx"),
                      ("Du Toit et al., NEJM 2015", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4416404/")]
        ),
        Note(
            id: "languages", title: "Two languages won't hold her back", months: 0...36, evidence: .advice,
            found: "The AAP says learning more than one language doesn't cause speech delays. Count her words across both: 25 in English and 25 in Spanish is 50 words.",
            howSure: "This is AAP guidance. If her words are late in both languages together, bring it up with her clinician.",
            tryThis: "Speak the language you're most comfortable in.",
            sources: [("AAP: children learning multiple languages", "https://www.healthychildren.org/English/ages-stages/gradeschool/school/Pages/7-Myths-Facts-Bilingual-Children-Learning-Language.aspx")]
        ),
        Note(
            id: "early", title: "Born early? Count from her due date", months: 0...24, evidence: .advice,
            found: "For a baby born early, the AAP suggests using her corrected age for milestones until she's 2: her age minus the weeks she came early. Born 8 weeks early and 4 months old now, she'd be expected to do what a 2-month-old does.",
            howSure: "This is AAP guidance. Her clinician can tell you which age to use.",
            tryThis: "Mina counts from her birthday. Pick the age above that matches her due date instead.",
            sources: [("AAP: corrected age for preemies", "https://www.healthychildren.org/English/ages-stages/baby/preemie/Pages/Corrected-Age-For-Preemies.aspx")]
        ),
    ]
}
