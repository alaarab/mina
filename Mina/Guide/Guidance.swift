import Foundation

/// The age-by-age content behind the Guide tab, and the typical ranges that
/// Today's goals start from. Plain data, in the spirit of AAP
/// guidance, with the stages laid end to end so every day through toddlerhood
/// falls in exactly one.

// MARK: Values

/// Typical ranges for a stage, in the guide and behind the goals on Today.
struct Expectation {
    var feedsPerDay: ClosedRange<Int>? = nil
    var mlPerFeed: ClosedRange<Double>? = nil
    var wetDiapersPerDay: Int? = nil
    var sleepHours: ClosedRange<Double>? = nil

    func feedsText() -> String { feedsPerDay.map { "\($0.lowerBound)–\($0.upperBound) a day" } ?? "Follow her routine" }
    func perFeedText(unit: VolumeUnit) -> String {
        guard let mlPerFeed else { return "Follow her routine" }
        let low = VolumeUnit.trim(unit.display(ml: mlPerFeed.lowerBound).rounded())
        let high = VolumeUnit.trim(unit.display(ml: mlPerFeed.upperBound).rounded())
        return "\(low)–\(high) \(unit.symbol) each"
    }
    func wetText() -> String { wetDiapersPerDay.map { "\($0)+ wet" } ?? "Follow her routine" }
    func sleepText() -> String { sleepHours.map { "\(VolumeUnit.trim($0.lowerBound))–\(VolumeUnit.trim($0.upperBound))h" } ?? "Follow her routine" }
}

struct GuideStage: Identifiable {
    let id: String
    let title: String
    let ageDays: ClosedRange<Int>
    let headline: String
    let expectation: Expectation
    let feeding: [String]
    let diapers: [String]
    let sleep: [String]
    let growth: [String]
    let milestones: [String]
    let checkups: [String]
    let watchFor: [String]
    var startMonth: Int? = nil

    /// Wet diapers to expect in a day. In the first week that climbs daily,
    /// faster than a stage does; the numbers are the ones the stages' own
    /// `diapers` notes give: 1, 2, 3, 4, then 6 or more from day 5.
    func wetDiapers(ageDays: Int?) -> Int? {
        guard let usual = expectation.wetDiapersPerDay else { return nil }
        guard let ageDays, (0...6).contains(ageDays) else { return usual }
        return ageDays < 4 ? ageDays + 1 : 6
    }

    enum SafeSleepPlace { case aboveSolids, underSleep }

    /// Where the Guide has it, until her first birthday. From six months what she may eat,
    /// and may not yet, stood before where she sleeps.
    var safeSleep: SafeSleepPlace? {
        guard let startMonth else { return .underSleep }
        return startMonth < 12 ? .aboveSolids : nil
    }

    /// The age at which any fever is a call right away. "Months 4–5" comes after it.
    var isUnderThreeMonths: Bool { ageDays.upperBound <= 90 }
}

// MARK: The content

/// Newborn ranges and sourced older-infant/toddler guidance. Not medical advice;
/// the pediatrician who has actually met the baby always wins.
enum Guidance {
    static func stage(forAgeDays days: Int) -> GuideStage {
        stages.first { $0.ageDays.contains(max(0, days)) } ?? stages[stages.count - 1]
    }

    /// Use calendar anniversaries for the transition at three months, where whom to
    /// call about a fever changes, and for all six-month-and-older ones.
    /// Day-only callers retain approximate ranges; app surfaces use the birthday.
    static func stage(birthDate: Date, on date: Date = .now, calendar: Calendar = .current) -> GuideStage {
        let birth = calendar.startOfDay(for: birthDate)
        let today = calendar.startOfDay(for: date)
        for stage in stages.reversed() {
            if let month = stage.startMonth,
               let boundary = calendar.date(byAdding: .month, value: month, to: birth), today >= boundary {
                return stage
            }
        }
        let days = calendar.dateComponents([.day], from: birth, to: today).day ?? 0
        // Three months are 89 to 92 days.
        let isThreeMonths = calendar.date(byAdding: .month, value: 3, to: birth).map { today >= $0 } ?? (days > 90)
        return stage(forAgeDays: isThreeMonths ? min(182, max(91, days)) : min(90, days))
    }

    static let sources: [(title: String, url: String)] = [
        ("CDC: food and feeding routines", "https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/how-much-and-how-often-to-feed.html"),
        ("AAP: how much formula", "https://www.healthychildren.org/English/ages-stages/baby/formula-feeding/Pages/amount-and-schedule-of-formula-feedings.aspx"),
        ("CDC: developmental checklists", "https://www.cdc.gov/act-early/milestones/index.html"),
        ("AASM: sleep duration", "https://aasm.org/recharge-with-sleep-pediatric-sleep-recommendations-promoting-optimal-health/"),
        ("AAP: swaddling", "https://www.healthychildren.org/English/ages-stages/baby/diapers-clothing/Pages/Swaddling-Is-it-Safe.aspx"),
        ("AAP: well-child visits", "https://www.aap.org/periodicityschedule"),
        ("HealthyChildren: breathing trouble", "https://www.healthychildren.org/English/tips-tools/symptom-checker/IFrame/Pages/symptomviewer.aspx?symptom=Breathing+Trouble"),
        ("AAP: when to call emergency services", "https://www.healthychildren.org/English/health-issues/injuries-emergencies/Pages/When-to-Call-Emergency-Medical-Services-EMS.aspx"),
        ("AAP: fever", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Fever"),
        ("AAP: signs of illness in a newborn", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Newborn+Illness+-+How+to+Recognize"),
        ("AAP: dehydration", "https://www.healthychildren.org/English/health-issues/injuries-emergencies/Pages/dehydration.aspx"),
        ("AAP: vomiting in the first year", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Vomiting+(0-12+Months)"),
        ("AAP: blood in stool", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Stools+-+Blood+In"),
        ("AAP: jaundice", "https://www.healthychildren.org/English/ages-stages/baby/Pages/Jaundice.aspx"),
        ("AAP: a newborn's diapers", "https://www.healthychildren.org/English/ages-stages/baby/Pages/Babys-First-Days-Bowel-Movements-and-Urination.aspx"),
        ("AAP: jaundiced newborn", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Jaundiced+Newborn"),
        ("AAP: unusual stool colors", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Stools+-+Unusual+Color"),
        ("AAP: bronchiolitis", "https://www.healthychildren.org/English/health-issues/conditions/chest-lungs/Pages/Bronchiolitis.aspx"),
        ("AAP: a newborn who gets enough milk", "https://www.healthychildren.org/English/ages-stages/baby/breastfeeding/Pages/How-to-Tell-if-Baby-is-Getting-Enough-Milk.aspx"),
        ("AAP: warning signs in breastfeeding", "https://www.healthychildren.org/English/ages-stages/baby/breastfeeding/Pages/Warning-Signs-of-Breastfeeding-Problems.aspx"),
        ("AAP: breastfeeding questions", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Breast-Feeding+Questions"),
        ("AAP: how often and how much", "https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/How-Often-and-How-Much-Should-Your-Baby-Eat.aspx"),
        ("AAP: weight in the first month", "https://www.healthychildren.org/English/ages-stages/baby/Pages/First-Month-Physical-Appearance-and-Growth.aspx"),
        ("AAP: formula-feeding questions", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Bottle-Feeding+(Formula)+Questions"),
        ("AAP: crying before 3 months", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Crying+Baby+-+Before+3+Months+Old"),
        ("AAP: crying from 3 months", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Crying+Child+-+3+Months+and+Older"),
        ("AAP: starting solid foods", "https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Starting-Solid-Foods.aspx"),
        ("AAP: when to introduce allergens", "https://www.healthychildren.org/English/healthy-living/nutrition/Pages/when-to-introduce-egg-peanut-butter-and-other-common-food-allergens-to-your-baby-food-allergy-prevention-tips.aspx"),
        ("AAP: her first tooth", "https://www.healthychildren.org/English/ages-stages/baby/teething-tooth-care/Pages/Babys-First-Tooth-Facts-Parents-Should-Know.aspx"),
        ("AAP: fluoride", "https://www.healthychildren.org/English/healthy-living/oral-health/Pages/FAQ-Fluoride-and-Children.aspx"),
        ("AAP: car seats facing the rear", "https://www.healthychildren.org/English/safety-prevention/on-the-go/Pages/Rear-Facing-Car-Seats-for-Infants-Toddlers.aspx"),
        ("CDC: starting solid foods", "https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/when-what-and-how-to-introduce-solid-foods.html"),
        ("AAP: vitamin D and iron", "https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Vitamin-Iron-Supplements.aspx"),
        ("AAP: what to drink before 5", "https://www.healthychildren.org/English/healthy-living/nutrition/Pages/Recommended-Drinks-for-Young-Children-Ages-0-5.aspx"),
        ("AAP: iron and anemia", "https://www.healthychildren.org/English/health-issues/conditions/chronic/Pages/Anemia-and-Your-Child.aspx"),
        ("AAP: honey and infant botulism", "https://www.healthychildren.org/English/health-issues/conditions/infections/Pages/Botulism.aspx"),
        ("AAP: a baby who has eaten honey", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Swallowed+Harmless+Substance"),
        ("AAP: why not cow's milk yet", "https://www.healthychildren.org/English/ages-stages/baby/formula-feeding/Pages/Why-Formula-Instead-of-Cows-Milk.aspx"),
        ("AAP: water and formula", "https://www.healthychildren.org/English/ages-stages/baby/formula-feeding/Pages/how-to-safely-prepare-formula-with-water.aspx"),
        ("AAP: preventing choking", "https://www.healthychildren.org/English/health-issues/injuries-emergencies/Pages/Choking-Prevention.aspx"),
        ("AAP: safe sleep", "https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/A-Parents-Guide-to-Safe-Sleep.aspx"),
        ("AAP: questions about SIDS", "https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/Sleep-Position-Why-Back-is-Best.aspx"),
        ("AAP: hepatitis A and jaundice", "https://www.healthychildren.org/English/health-issues/vaccine-preventable-diseases/Pages/Hepatitis-A.aspx"),
    ]

    static let olderEveryday = [
        // "Once your child has a tooth, you should be brushing them twice a day with a smear of fluoride toothpaste the size of a grain of rice"; "Once your child turns 3 … a
        // pea-sized amount" (AAP: her first tooth); "It is recommended that children have varnish applied 2 to 4 times per year until they are 5 years old." (AAP: fluoride)
        "Brush her teeth twice a day from the first one on, with a smear of fluoride toothpaste the size of a grain of rice; from age 3, the size of a pea. Her pediatrician or dentist can also put fluoride varnish on them, 2 to 4 times a year.",
        // "All infants and toddlers should ride in a rear-facing seat as long as possible until they reach the highest weight or height allowed by their car safety seat
        // manufacturer. Most convertible seats have limits that will allow children to ride rear facing for 2 years or more."
        "In the car, she rides facing the rear for as long as her seat's height and weight limits allow, in most seats past her second birthday.",
        "Use Food to record meals, snacks and allergens; notes can record routines, toilet learning and questions for visits.",
        "Keep logging naps and nights, growth, medicine and family memories. Earlier entries stay in History.",
        "Read and play together. Use the CDC checklist for her age and discuss concerns or lost skills with her clinician.",
    ]

    static let olderWatchFor = ["Discuss feeding, growth or development concerns with her clinician. Report any skills she has lost."]

    /// Whom to call is what the AAP's pages in `sources` say. Ask finds these by
    /// their words, and so does its model: keep them short.
    static let olderCallTheDoctor = [
        // "Significant dehydration with signs and symptoms like sunken eyes, not making tears or urinating, lethargy"; "Hard to wake up"
        "Call 911 for trouble breathing, blue or grey lips or face, vomiting blood, a lot of blood in her stool, sunken eyes with no tears or urine, lethargy, or if she won't wake up. Very hard to wake: emergency department now.",
        // "Call Doctor or Seek Care Now": "Fever higher than 104° F (40° C)"
        // Its other limits are for calling "Within 24 Hours": "Age 6-24 months old with fever that lasts more than 48 hours. There are
        // no other symptoms"; "Fever lasts more than 3 days"; "Fever returns after being gone more than 24 hours". "About fever" asks for more.
        // "No urine in more than 8 hours, dark urine, very dry mouth and no tears."
        "Call her pediatrician about fever, and now if it's higher than 104°F (40°C). Call about persistent vomiting or blood in stool, and now about dehydration: peeing less, no urine in more than 8 hours, a dry mouth or fewer tears. Green vomit: emergency department now. Bring the log and describe changes from her usual pattern.",
        // "Nonstop crying lasts more than 2 hours. Your child can't be consoled"
        // "Screaming child and can't be consoled"; "Stiff neck (can't move neck normally)"; "Cries when you touch or move your child"
        "Nonstop crying for more than 2 hours that nothing settles: call her pediatrician now. Screaming that nothing settles, a stiff neck, or crying when she's touched or moved: emergency department now.",
        // "Jaundice (yellow discoloration of the skin and the white of the eyes)"
        // "Call your pediatrician if your child develops any of the symptoms associated with hepatitis, including jaundice"
        "Yellow skin, or yellow in the whites of her eyes: call her pediatrician.",
        // "Stool is light gray or white and occurs 2 or more times"; "Strange color without a cause lasts more than 24 hours. Exception: green stools."
        // "90% of red stools are not caused by blood"; under "Call Doctor or Seek Care Now": "Tarry or black-colored stool (not dark green)"; "Medicines. Iron"
        "White or light gray stool more than once, or red stool for over a day that no food, drink or medicine explains: call her pediatrician. Black or tarry stool (not dark green), if she takes no iron: call her pediatrician now.",
    ]

    static let disclaimer = "These are general ranges drawn from pediatric guidance. Every baby is different; her pediatrician knows her, this app does not. Not medical advice."

    /// Said where a temperature or a medicine for a fever is typed as well.
    // "Fever in baby less than 12 weeks old. Caution: do NOT give your baby any fever medicine before being seen."
    static let feverUnderThreeMonths = "Rectal temperature of 100.4°F (38°C) or higher under 3 months old: \(callRightAway)"
    private static let callRightAway = "call right away, day or night. Don't give her fever medicine before she's been seen."

    /// Only where the number is typed. Mina doesn't ask how it was taken, so to alerts and colors this is no fever.
    // "Your child has a true fever if": "Under the arm (armpit) temperature: 99° F (37.2° C) or higher"
    static let armpitFeverUnderThreeMonths = "Under her arm, 99°F (37.2°C) or higher counts as a fever. Under 3 months old: \(callRightAway)"

    // "Contact Doctor Within 24 Hours": "Age 3-6 months old with fever"
    // "Call Doctor or Seek Care Now": "Fever higher than 104° F (40° C)"
    static let feverFromThreeMonths = "Rectal temperature of 100.4°F (38°C) or higher from 3 to 6 months old: call her pediatrician within 24 hours. Higher than 104°F (40°C): call her pediatrician now."

    /// "When to get help" for her age. Without a birthday she may be a newborn.
    static func whenToGetHelp(_ stage: GuideStage?) -> [String] {
        guard let stage, !stage.isUnderThreeMonths else { return callTheDoctor }
        return stage.startMonth == nil ? [feverFromThreeMonths] + callTheDoctor.dropFirst() : olderCallTheDoctor
    }

    /// Before three months. The words above each line are the pages' own, for what it says and whom to call.
    static let callTheDoctor: [String] = [
        feverUnderThreeMonths,
        // "Dehydration suspected. No urine in more than 8 hours, dark urine, very dry mouth and no tears."; "for infants, fewer than six wet diapers per day"; "Sunken soft spot of the head"
        // "Significant dehydration with signs and symptoms like sunken eyes, not making tears or urinating, lethargy"
        // Both counts start after day 5: until then the lists above expect one wet diaper a day, then two.
        "After day 5, fewer than 6 wet diapers a day or no urine in more than 8 hours; at any age, dark urine, a dry mouth or a sunken soft spot: call her pediatrician now. Sunken eyes or lethargy as well: call 911.",
        // "Signs are having to wake up for feeds or can't finish feeds."; "Hard to wake up"; "Can't wake up"
        "Won't wake for feeds, or refuses two feeds in a row: call her pediatrician now. Hard to wake: emergency department now. Can't be woken: call 911.",
        // "Breathing is much faster than normal"; "Struggling for each breath or short of breath."; "New moaning or grunting noises with each breath"
        // "They may widen their nostrils"; "Ribs are pulling in with each breath"
        "Breathing fast: call her pediatrician now. Trouble breathing, with grunting, flaring nostrils, or ribs pulling in at each breath: call 911.",
        // "Bluish (or gray) lips, tongue or face now"
        "Blue or grey lips, tongue or face: call 911.",
        // "Vomiting is forceful. It becomes projectile and shoots out."; "Bile (green color) in the vomit."; "Vomiting blood"; "Significant blood in stools"
        "Forceful or green vomiting, or blood in the stool: call her pediatrician now, or if the vomit is green go to an emergency department now. Vomiting blood, or a lot of blood in the stool: call 911.",
        // "Your baby's skin turns more yellow."; "Your baby's abdomen, arms, or legs are yellow."; "The whites of your baby's eyes are yellow."; "Jaundice began during the first 24 hours of life"
        // "Feeding poorly (such as poor suck, does not finish)"; "Hard to wake up"
        "Yellow skin that deepens or reaches her belly, arms or legs, yellow in the whites of her eyes, or any yellow in her first 24 hours: call her pediatrician now. If she also feeds poorly or is hard to wake: emergency department now.",
        // "Tarry or black-colored stool (not dark green)"; "Stool is light gray or white and occurs 2 or more times"
        // White and gray are "during office hours" on the page. "Now" is ours: the same page names liver disease, and it's one line for all of them.
        // "Liver disease. Babies with blocked bile ducts have stools that are light gray or pale yellow." What is usual: "runny, mustard-colored"; on formula "tan or yellow"
        "White, light gray, red, or black (not dark green) stool after the first meconium days, or a pale yellow instead of mustard or tan: call her pediatrician now.",
        // "Nonstop crying lasts more than 2 hours. Your baby can't be consoled"; "Change in cry, such as weak cry or strange cry"
        // The second is under "Go to ER Now" on the page for the first month.
        // "Cries when you touch, move or hold your baby" is under "Call Doctor or Seek Care Now" before 3 months,
        // "Cries when you touch or move your child" under "Go to ER Now" from then on.
        "Nonstop crying for more than 2 hours that nothing settles, a cry that sounds unlike her, or crying when she's touched, moved or held: call her pediatrician now. A weak or strange cry in her first month, or crying when she's touched or moved from 3 months on: emergency department now.",
    ]

    static let everyday: [String] = [
        "Tummy time from the first days: a few minutes at a time, several times a day, while she's awake and you're watching.",
        "Burp her midway through and after feeds. Hiccups and spit-up are normal.",
        "Sponge baths until the cord stump falls off, then 2–3 baths a week is plenty.",
        "Peeling skin, baby acne and tiny white bumps (milia) in the first weeks clear on their own.",
        // "Babies in the first 6 months after birth do not need water or other liquids such as juices in addition to formula or breast milk, unless a
        // pediatrician specifically advises you otherwise."; "Extra water … can lead to major health problems, including seizures. So, always mix formula
        // as directed by the manufacturer"; "Infant botulism occurs mostly in babies younger than 6 months of age."
        "Only breast milk or formula for now: no honey or cow's milk, and no water or juice unless her pediatrician tells you to. Mix formula just as its label says: extra water can cause a seizure.",
        "Cluster feeding and fussy evenings are normal, especially weeks 2 through 8.",
        "You can't spoil a newborn. Hold her as much as you like.",
        "Take turns sleeping. A rested parent is part of her care too.",
    ]

    static let solids: [String] = [
        // "Your child can begin eating solid foods at about 6 months. Introducing foods before 4 months is not recommended."; "Sits up alone or with support.";
        // "Can control their head and neck."; "Opens their mouth when you offer food."; "Swallows food rather than pushes it back out onto their chin."; "Brings objects to their mouth."
        "Start at about 6 months, when she sits with support, holds her head steady, brings things to her mouth, opens it for food and swallows instead of pushing it out. Not before 4 months.",
        // "Introduce one "single-ingredient" new food from any food group every 3 to 5 days." On its page about allergens: "wait at least a day before starting another."
        "One new food at a time, a few days apart, shows what she reacts to. Mina can tag the nine common allergens, so you can tell her clinician what she tried and when.",
        // "Be sure to include foods that provide iron and zinc, such as baby food made with meat or iron-fortified cereals."
        "From the start, give her foods with iron: meat, or baby cereal with added iron.",
        // "you can start to introduce the more highly allergenic foods. These include common foods like egg, nut products, yogurt or other dairy, wheat, sesame, soy, fish and shellfish.";
        // "Studies suggest that waiting longer can increase the chance of developing an allergy."; "Start with small tastes."; "Then, keep in their diet routinely";
        // "mixing and thinning out a small amount of peanut butter in cereal, pureed fruit or yogurt" (AAP: when to introduce allergens)
        "Don't put off egg, peanut, yogurt, wheat, soy, sesame and fish: waiting can raise the chance of an allergy. After a few first foods without trouble, give small tastes, like a little smooth peanut butter thinned into cereal, and then keep them in her meals.",
        // "If your baby has or had severe, persistent eczema or an immediate allergic reaction to any food—especially a highly allergenic food such as egg—… You should talk with
        // your child's pediatrician first to best determine how and when"
        "Severe eczema, now or before, or a reaction to a food such as egg: ask her pediatrician first how and when to give those.",
        // "Foods should be soft or pureed"; "Always watch your child while they are eating."
        "Soft or pureed food, sitting upright, with you watching.",
        // "offer your child a cup when they start eating solid foods, usually around 6 months"
        // https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Discontinuing-the-Bottle.aspx
        "Offer her a cup at meals from the start.",
    ]

    // "Newborn girls may have a small spot of blood in the diaper, also usually in the first week after birth; this blood is caused by the birth parent's hormones
    // affecting the baby's uterus. After that time, however, the presence of actual blood in the urine or a bloody spot on the diaper is never normal, and your
    // pediatrician should be notified." (AAP: a newborn's diapers) The symptom checker has it start "any time from 2-10 days of life"; this goes by the stricter page.
    static let spotOfBlood = "Newborn girls may have a small spot of blood in the diaper, usually in the first week, from their birth parent's hormones. Blood in her stool, or any in her diaper after that week: call her pediatrician."

    // MARK: Safe sleep

    // The AAP's page on safe sleep, read December 25, 2026. "Unless mentioned otherwise, all these recommendations are for babies up to 1 year of age."
    // A line each, because Ask shows the ones it was asked about.

    // "Place your baby on their back for all naps & at night."; "The side position is just as dangerous as the stomach position"
    // "But if they're comfortable rolling both ways (back to tummy, tummy to back), then you don't need to keep turning your baby to their back again.
    // Just be sure that there are no blankets, pillows, stuffed toys or bumper pads in your baby's bed."
    static let onHerBack = "On her back for every nap and every night, never on her side or tummy. Once she rolls both ways with ease, you don't need to keep turning her back, as long as nothing else is in her bed."

    // "Place your baby in a crib, bassinet, portable crib or play yard"; "Any surface that inclines more than 10 degrees isn't safe"
    // "Use a fitted sheet only—nothing else should be in the crib with your baby."
    static let bareCrib = "In a crib, bassinet or play yard, on a firm, flat mattress with a fitted sheet and nothing else: no pillow, blanket, bumper or toy."

    // "share a room with your baby for at least the first 6 months of life"; "avoid bed sharing with their baby under any circumstances"
    // "If you bring your baby into your bed to feed or comfort them, place them back in their own sleep space before you go to sleep."
    // "If there is any possibility that you might fall asleep while your baby is in your bed, remove pillows, blankets, sheets and other items that could cover
    // your baby's face, head or neck or lead to overheating. If you do fall asleep, be sure to move your baby back to their own sleep space as soon as you wake up."
    // "the AAP states unequivocally that there is no safe way to sleep with your baby on the same bed, chair, couch or other surface." (AAP: questions about SIDS)
    static let herOwnBed = "In your room for at least her first 6 months, but never in your bed: there is no safe way to share it. If you feed her there, put her back in her own before you go to sleep. In case you nod off all the same, first take away pillows, blankets, sheets and anything else that could cover her or make her too hot, and move her back as soon as you wake."

    // "Avoid falling asleep with your baby in other spots, too. The risk of sleep-related infant death is up to 67 times higher when infants sleep with someone
    // on a couch, soft armchair or cushion."
    static let neverOnASofa = "Never asleep with someone on a sofa, soft armchair or cushion. That is far worse: the risk there is up to 67 times higher."

    // "If your baby falls asleep in a car seat, stroller, swing, infant carrier or sling, you should move them to a firm sleep surface on their back as soon as possible."
    static let outOfHerSeat = "If she falls asleep in a car seat, stroller, swing, carrier or sling, move her to a firm, flat bed on her back as soon as you can."

    // "Your baby only needs one more layer than you would wear"; "If you're worried about your baby getting cold, you can dress them in layers of clothing or use
    // a wearable blanket."; "Don't put a hat on your baby while indoors once you're home from the hospital."; "Don't use weighted blankets, sleepers, swaddles or
    // other weighted objects on or near your baby."; "sweating, a hot chest or flushed skin"
    static let notTooWarm = "One layer more than you wear, or a wearable blanket if you think she's cold. No hat indoors, and nothing weighted. Sweating, a hot chest or flushed skin mean she is too warm."

    // "When your baby looks like they're trying to roll over, you should stop swaddling them. The risk of suffocation is higher if your baby rolls to their stomach
    // while they're swaddled. Rolling over usually happens around 3 to 4 months, but it can happen earlier."
    static let stopSwaddling = "Stop swaddling her once she looks like she's trying to roll, usually around 3 to 4 months or sooner."

    // Said once it is ticked that she rolls. The AAP's page on swaddling: "Stop swaddling as soon as your baby shows any signs of trying to roll over."
    // "Sleep sacks that do not swaddle and allow the baby to move freely can be used as long as you want."
    static let noMoreSwaddling = "Now that she rolls, no more swaddling: on her tummy in a swaddle, she could suffocate. A sleep sack she can move freely in is fine."

    // "Don't smoke anywhere near your baby, even if you're outside. This includes vaping"
    static let noSmoke = "No smoking or vaping anywhere near her, outside too."

    static let safeSleep = [onHerBack, bareCrib, herOwnBed, neverOnASofa, outOfHerSeat, notTooWarm, stopSwaddling, noSmoke]

    // MARK: Not yet

    // What the AAP's pages say to keep from her, each with its age. The food sheet
    // and Ask show these lines, picked by `FoodAdvice`. Pages read December 25, 2026.

    // "The American Academy of Pediatrics (AAP) recommends that you do not give honey to a baby younger than 12 months."
    // "Children under 1 year should not be given honey or liquid honey products."; "Without prompt treatment, botulism can be life-threatening."
    static let honey = "No honey or honey products before 12 months. They can cause infant botulism, which is rare but can be life-threatening."

    // "If your baby has eaten honey (or another honey product), don't panic!"; "The risk to your baby is very small."; "3-30 days after eating botulinum
    // spores"; "Usually starts with constipation. Other symptoms are trouble swallowing with lots of drooling and a poor suck. … It can cause weakness such as
    // a floppy head or limp arms and legs. Your baby may also have droopy eyes, a weak cry and seem more tired. Call your doctor now if your baby has any of these symptoms."
    static let afterHoney = "If she has had some, don't panic: the risk to her is very small. For the next 30 days, call her pediatrician now if she is constipated, drools a lot, has trouble sucking or swallowing, droopy eyes, a weak cry, a floppy head or limp arms and legs, or seems more tired."

    // "your baby should not receive any cow's milk (or other non-human milk or milk substitute) until they are about 12 months of age unless no alternative is available."
    // "can stress a newborn's immature kidneys"; "lacks the proper amounts of iron, vitamin C and other nutrients that infants need"
    static let cowsMilk = "No cow's milk to drink before about 12 months, nor any other milk in place of breast milk or formula: it has too little iron and other nutrients for her, and is hard on her kidneys."

    // "Babies younger than 12 months should not be given juice."
    // On constipation the same site has: "Age over 1 month old only on breast milk or formula, add fruit juice", as a treatment. So this leaves her pediatrician room.
    static let juice = "No juice before 12 months, unless her pediatrician has told you to give it, for constipation for instance."

    // "Never give extra water to infants younger than 6 months. Reason: too much water can cause a seizure."
    // "it is OK to offer a little water when you begin to give your baby solid foods. Use an open, sippy or strawed cup and limit water to no more than 1 cup (8 ounces) each day."
    // Its page on bottle-feeding is stricter, so this goes by that one: "Limit water for infants age 6 to 12 months: don't give more than 4 ounces (120 mL) of extra water per day.
    // On hot days, can give up to 8 ounces (240 mL) per day (AAP)."
    static let water = "No water before about 6 months, unless her pediatrician has told you to give it: too much can cause a seizure. Once she eats solids, a little from a cup is fine, up to 4 oz (120 ml) a day, or 8 oz (240 ml) on a hot day."

    // "Foods to avoid under 1 year of age include hot dogs (including meat sticks, or baby food "hot dogs"); nuts and seeds; chunks of meat or cheese; whole grapes;
    // popcorn; chunks of peanut butter; raw vegetables; fruit chunks, such as apple chunks; and hard, gooey or sticky candy."
    // "Keep high-risk foods from children until 4 years of age or older … round, firm foods, such as hot dogs or grapes, can be served if completely chopped into tiny pieces."
    // "Cut food for infants and young children into pieces no larger than one-half inch"
    static let chokingFoods = "Until she is 4 or older, keep from her what she could choke on: hot dogs, sausages, meat sticks, whole grapes, nuts, seeds, popcorn, marshmallows, chewing gum, hard, gooey or sticky candy, raw vegetables, and chunks of raw fruit, meat, cheese or peanut butter. Grapes, and hot dogs once she is 1, can be served completely chopped into tiny pieces. Cut the rest of her food no bigger than half an inch (1 cm)."

    // "Do not put baby cereal in a bottle because your baby could choke. … However, cereal in a bottle may be recommended if your baby has reflux. Be sure to check with your child's doctor."
    static let cerealInABottle = "No cereal in her bottle: she could choke. If it's for reflux, ask her pediatrician first."

    /// "Not for her yet", from the first tastes on. Before them, one line of `everyday` has it.
    static func notYet(_ stage: GuideStage) -> [String] {
        if stage.id == "month-4" || stage.startMonth == 6 || stage.startMonth == 9 { return [honey, cowsMilk, juice, water, chokingFoods, cerealInABottle] }
        return stage.startMonth.map { $0 < 48 } ?? false ? [chokingFoods] : []
    }

    // "Vitamin D supplements of 400 IU (10 mcg) per day are recommended for babies up until age one year"; "unless they are consuming more than 27 ounces per day of
    // commercial formula" (AAP: vitamin D and iron)
    private static let vitaminD = "Vitamin D: 400 IU a day until she's 1, unless she has over 27 oz (800 ml) of formula a day."

    // "Try to make your baby's first dental appointment after the eruption of the first tooth and by his or her first birthday." (AAP: her first tooth)
    // "If it does not have fluoride or you have well water that does not contain fluoride, ask your pediatrician or dentist"
    // (AAP: fluoride)
    private static let firstDentist = "First dentist visit: once her first tooth is through, and by her first birthday. Ask there whether your water has enough fluoride."

    static let stages: [GuideStage] = [
        GuideStage(
            id: "days-1-3", title: "Days 1–3", ageDays: 0...2,
            headline: "Tiny tummy, lots of sleep. Everything is small right now, and that's right.",
            expectation: Expectation(feedsPerDay: 8...12, mlPerFeed: 15...60, wetDiapersPerDay: 1, sleepHours: 16...18),
            feeding: [
                "Feed on demand, at least every 2–3 hours, 8–12 times a day. Her stomach holds about a teaspoon on day one and a shot glass by day three.",
                "Bottles: 0.5–2 oz (15–60 ml) per feed. Formula-fed babies usually take a little more each day.",
                "Nursing: 10–20 minutes a side is typical. Colostrum comes in tiny amounts and that is exactly right. Milk usually comes in around day 3–5.",
                "Wake her to feed if she's slept 3–4 hours, until she is back to her birth weight.",
            ],
            diapers: [
                "Day 1: at least 1 wet and 1 stool. Day 2: 2 wet. Day 3: 3 wet.",
                "First stools are meconium: black, sticky and tar-like. Normal.",
                "By day 3–4 stools turn green, then yellow.",
                spotOfBlood,
            ],
            sleep: [
                "16–18 hours a day, in 1–3 hour stretches around the clock.",
                "Always on her back, on a firm flat surface, with nothing loose in the bassinet.",
            ],
            // "Lose no more than 8%-10% of their birth weight in the first few days after birth"
            growth: ["She'll lose up to 8–10% of her birth weight in the first days. That is expected. Any more: call her pediatrician."],
            milestones: [
                "Rooting and sucking reflexes, tight fists, startles at noise.",
                "Sees about 8–12 inches, roughly your face while feeding.",
            ],
            checkups: [
                "Hepatitis B vaccine, hearing screen and newborn blood screen happen before you leave the hospital.",
                "Pediatrician visit at 3–5 days old, or 1–2 days after discharge.",
            ],
            watchFor: [
                "Fewer wet diapers than her age in days (day 2 with only 1 wet).",
                "Yellow skin or eyes that seems to spread (jaundice).",
                "Too sleepy to wake for feeds, or not latching or taking a bottle.",
            ]
        ),
        GuideStage(
            id: "first-week", title: "First week", ageDays: 3...6,
            headline: "Milk is coming in and diapers pick up. Feeds are frequent and short.",
            expectation: Expectation(feedsPerDay: 8...12, mlPerFeed: 30...60, wetDiapersPerDay: 4, sleepHours: 16...18),
            feeding: [
                "8–12 feeds a day, every 2–3 hours. Cluster feeding in the evening is normal.",
                // "In the first week after birth, babies should be eating no more than about 1 to 2 ounces (30 to 60 ml) per feed." (AAP: how much formula)
                "Bottles: 1–2 oz (30–60 ml) per feed.",
                "Milk comes in around day 3–5: breasts feel fuller and you'll hear her swallowing.",
                "Keep waking her if she goes past 4 hours, until she's regained her birth weight.",
                // "The AAP recommends 400 IU of supplemental vitamin D daily, beginning in the first few days of life."
                // https://www.healthychildren.org/English/ages-stages/Your-Childs-Checkups/Pages/Your-Checkup-Checklist-Newborn-Visit-2-to-5-days-old.aspx
                // "all infants receive a vitamin D supplement (unless they are consuming more than 27 ounces per day of commercial formula"
                // https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Vitamin-Iron-Supplements.aspx
                "Vitamin D: 400 IU a day from these first days on, unless she drinks more than 27 oz (800 ml) of formula a day. Ask her pediatrician about drops.",
            ],
            diapers: [
                "Day 4: 4 wet. From day 5: 6 or more pale-yellow wet diapers a day.",
                // "at least 3 to 4 of these per day" (AAP: a newborn who gets enough milk); "If your baby is formula-fed, they should have at least one bowel movement a day." (AAP: a newborn's diapers)
                "Stools turn mustard-yellow and seedy (breastfed) or tan and pastier (formula). 3–4 or more a day is typical; on formula, at least 1.",
                "Pink or orange 'brick dust' in the diaper in the first days is urate crystals. Mention it if it lasts past day 4.",
                spotOfBlood,
            ],
            sleep: ["16–18 hours a day in short stretches. Day and night are the same to her for now."],
            growth: ["Weight loss should stop around day 5 and start turning around."],
            milestones: ["Turns toward your voice, calms when held, brief moments of eye contact."],
            checkups: ["First pediatrician visit: weight, jaundice check, feeding review. Bring this log."],
            watchFor: [
                "Fewer than 6 wet diapers after day 5.",
                // "3 wet diapers per day can be normal while milk is coming in. Wet diapers should start increasing by day 5 of life."; "In the first few days
                // after birth, a baby should have 2 to 3 wet diapers each day." (AAP: breastfeeding questions; how often and how much)
                "Fewer than 3 wet diapers on day 4 or 5.",
                // Under "Contact Doctor Within 24 Hours": "Day 2-4 of life and no stool in more than 24 hours" (AAP: breastfeeding questions)
                "No stool in 24 hours during the first week.",
                "Fever of 100.4°F (38°C) or higher means a call, at this age always.",
            ]
        ),
        GuideStage(
            id: "week-2", title: "Week 2", ageDays: 7...13,
            headline: "Back toward birth weight. A growth spurt often lands around day 7–10.",
            expectation: Expectation(feedsPerDay: 8...12, mlPerFeed: 60...90, wetDiapersPerDay: 6, sleepHours: 15...17),
            feeding: [
                "Still 8–12 feeds a day, roughly every 2–3 hours, 2–3 oz (60–90 ml) per bottle.",
                "Formula rule of thumb: about 2.5 oz per pound of body weight per day.",
                // Goals and Today go on with it until two weeks. "If your baby sleeps longer than 4 to 5 hours during the first few weeks after birth and
                // starts missing feedings, wake them up and offer a bottle." (AAP: how much formula)
                "Keep waking her if she goes past 4 hours, until she's regained her birth weight.",
                "A growth spurt around 7–10 days: she seems hungrier for a day or two, then settles.",
            ],
            diapers: ["6+ wet and 3–4+ dirty a day; on formula, at least 1 dirty. Breastfed stools are loose and yellow; that's not diarrhea."],
            sleep: ["15–17 hours in 2–4 hour stretches. The longest stretch, often at night, is 3–4 hours."],
            growth: ["Back to birth weight by 10–14 days, then gaining about 5–7 oz (150–200 g) a week."],
            milestones: ["Lifts her head briefly in tummy time, follows a face slowly, hands mostly fisted."],
            checkups: [
                "A weight check around 2 weeks if the doctor asked for one.",
                "The cord stump usually falls off between 1 and 3 weeks.",
            ],
            watchFor: [
                "Not back to birth weight by 2 weeks.",
                "Redness, swelling or a smell around the cord stump.",
            ]
        ),
        GuideStage(
            id: "weeks-3-4", title: "Weeks 3–4", ageDays: 14...27,
            headline: "Bigger feeds, slightly longer gaps, and the fussy evenings start to peak.",
            expectation: Expectation(feedsPerDay: 7...10, mlPerFeed: 90...120, wetDiapersPerDay: 6, sleepHours: 15...17),
            feeding: [
                "7–10 feeds a day, 3–4 oz (90–120 ml) per bottle, every 3–4 hours. Around 24 oz a day total for formula.",
                // "Nurse at least 8 to 12 times every 24 hours." `Goals.fewestNursings` has the page, and why it ends with her fourth week.
                "If she nurses, at least 8 times in 24 hours. Mina's goal is 8 while most of her feeds are nursing.",
                "Once she's above birth weight and gaining, let her take a longer stretch at night if she wants it.",
                "Growth spurts at 2–3 weeks and again around 6 weeks.",
            ],
            diapers: ["6+ wet a day. Stool frequency starts to vary; some breastfed babies go once a day, some after every feed."],
            sleep: [
                "15–17 hours. Wake windows are about 45–60 minutes.",
                // "Frequent waking is developmentally appropriate"; "Sleeping undisturbed for prolonged periods at this age is not healthy."
                // https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/Sleeping-Through-the-Night.aspx
                "Night stretches of 3–4 hours are common. Waking often is healthy at this age.",
                "Fussy evenings build from now through 6 weeks. It's a phase, not a verdict on your parenting.",
            ],
            // "They tend to grow between 1 ½ and 2 inches (3.8 to 5 cm) during this month."
            // https://www.healthychildren.org/English/ages-stages/baby/Pages/First-Month-Physical-Appearance-and-Growth.aspx
            growth: ["Gaining 5–7 oz a week, and 1.5–2 inches (4–5 cm) longer in this first month."],
            milestones: [
                "Holds her head up briefly, moves it side to side in tummy time, focuses on faces.",
                "First real smiles show up around 4–6 weeks.",
            ],
            checkups: ["1-month visit: weight, length, head size, and the second hepatitis B dose (sometimes at 2 months instead)."],
            watchFor: [
                "Still under her birth weight.",
                "Crying that can't be soothed for hours every day: talk to the doctor about colic and reflux.",
                "Spit-up is normal. Forceful vomiting or green vomit is not.",
            ]
        ),
        GuideStage(
            id: "month-2", title: "Month 2", ageDays: 28...55,
            headline: "Smiles arrive, nights stretch out a bit, and the 2-month shots come.",
            expectation: Expectation(feedsPerDay: 6...8, mlPerFeed: 120...150, wetDiapersPerDay: 6, sleepHours: 14...17),
            feeding: [
                "6–8 feeds a day, 4–5 oz (120–150 ml) per bottle, every 3–4 hours. About 24–32 oz a day total.",
                "She may take more per feed and go longer between them.",
                // As in the first week, until her first birthday.
                "Vitamin D: 400 IU a day, unless she has over 27 oz (800 ml) of formula a day.",
            ],
            diapers: ["6+ wet a day. Breastfed babies may stool less often now, even every few days, and that's fine if it's soft."],
            sleep: [
                "14–17 hours. Wake windows 60–90 minutes. Night stretches of 4–6 hours are possible.",
                "Day/night confusion usually sorts itself out around 6–8 weeks.",
            ],
            growth: ["About 1.5–2 lb gained per month in these early months."],
            milestones: [
                "Social smiles around 6–8 weeks, cooing, follows objects with her eyes, holds her head up in tummy time, hands starting to open.",
                "Crying peaks around 6 weeks, then eases.",
            ],
            checkups: ["2-month visit: first big round of vaccines (DTaP, IPV, Hib, PCV, rotavirus, HepB). Expect a fussy, sleepy day after."],
            watchFor: [
                "Not smiling or reacting to your voice by 2 months.",
                "Mild fever after vaccines is common, but 100.4°F or higher under 3 months still means a call.",
            ]
        ),
        GuideStage(
            id: "month-3", title: "Month 3", ageDays: 56...90,
            headline: "Steadier head, real laughs, and longer nights for many babies.",
            expectation: Expectation(feedsPerDay: 5...7, mlPerFeed: 120...180, wetDiapersPerDay: 6, sleepHours: 14...16),
            feeding: [
                "5–7 feeds a day, 4–6 oz (120–180 ml) each. Around 24–32 oz a day; more than 32 oz is worth mentioning to the doctor.",
                "Vitamin D goes on as before, until she's 1.",
            ],
            diapers: ["6+ wet a day. Stools vary widely; soft is what matters."],
            sleep: [
                "14–16 hours. Wake windows 60–90 minutes. Many babies do a 5–6 hour stretch at night now.",
                "Naps consolidate slowly; 4–5 naps a day is still typical.",
            ],
            // "babies gain between 1.5 and 2 pounds (0.7 to 0.9 kg) and grow 1 to 1.5 inches (2.5 to 4 cm) each month during this period", from 1 to 3 months
            // https://www.healthychildren.org/English/ages-stages/baby/Pages/Physical-Appearance-and-Growth-1-To-3-Months.aspx
            growth: ["About 1.5–2 lb and 1–1.5 inches (2.5–4 cm) a month.", "A growth spurt around 3 months is common."],
            milestones: ["Holds her head steady, pushes up on her forearms, bats at toys, brings her hands together, laughs and squeals, knows you."],
            checkups: ["No routine visit at 3 months. The next one is at 4 months."],
            watchFor: [
                "Not holding her head up or not tracking objects by 3 months.",
                "Drooling and chewing on hands is normal and not necessarily teething.",
            ]
        ),
        GuideStage(
            id: "month-4", title: "Months 4–5", ageDays: 91...182,
            headline: "Rolling, grabbing, babbling. She may wake more at night for a while; such phases come and go.",
            expectation: Expectation(feedsPerDay: 5...6, mlPerFeed: 150...210, wetDiapersPerDay: 6, sleepHours: 12...16),
            feeding: [
                // "4 months old: 6 ounces (180 mL) per feeding" (the AAP's symptom checker, Bottle-Feeding (Formula) Questions); "By 6 months: … 6 to 8 ounces (180–240 mL) at each of 4 or 5 feedings in 24 hours."; "usually
                // drink no more than an average of about 32 ounces" (AAP: how much formula); "at about 6 months. Introducing foods before 4 months is not recommended." (CDC: starting solid foods)
                "5–6 feeds a day, 5–7 oz (150–210 ml). Still milk only; solids usually wait until about 6 months.",
                "More than 32 oz of formula a day is worth mentioning to the doctor.",
                vitaminD,
            ],
            diapers: ["6+ wet a day."],
            sleep: [
                // "4–12 months 12–16 hours (including naps)" (the AASM's, on the CDC's page about sleep)
                "12–16 hours, naps included.",
                // No page of the AAP's or the CDC's has hours awake by age. These are `Predictor.wakeWindow`'s. "Pay attention to signs of being sleepy or overtired."
                "1.5–2 hours awake between naps is Mina's own estimate; her sleepy signs come first.",
                // "night waking phases come and go in the first few years of life, often without any explanation"
                // https://www.healthychildren.org/English/healthy-living/sleep/Pages/sleeping-like-a-baby-restless-nights-and-tips-from-the-front-lines.aspx
                "Phases of more night waking come and go, often for no clear reason.",
            ],
            // "infants double their birth weight (typically at about 4 months of age)"; "By 6 months, most babies have doubled their birth weights."
            growth: ["Roughly double her birth weight by 4–6 months."],
            milestones: ["Rolls tummy to back, grabs and holds toys, babbles, laughs, may push down with her legs when held standing."],
            checkups: [
                // "the second doses of the following vaccines: Rotavirus … DTaP … Hib … PCV … IPV". Hepatitis B, in the 2-month round, isn't among them.
                // https://www.healthychildren.org/English/ages-stages/Your-Childs-Checkups/Pages/Your-Checkup-Checklist-4-Months-Old.aspx
                "4-month visit: second doses of the rotavirus, DTaP, Hib, pneumococcal and polio vaccines.",
                // "At four months of age infants who are partially or completely breastfeeding should be supplemented with 1 mg/kg per day of oral iron until appropriate iron-containing
                // complementary foods … are introduced" (AAP: vitamin D and iron, 2022). In June 2026: "Breast-fed babies can also benefit from iron supplements starting around
                // 6 months." (AAP: iron and anemia). The two differ on when, so this is a question for that visit, without a dose.
                "If she nurses, even in part, ask then about iron drops until she eats foods with iron.",
                // "as early as 4 to 6 months"; "If your baby has or had severe, persistent eczema or an immediate allergic reaction to any food … talk with your child's pediatrician first"
                "Severe eczema, or a reaction to a food such as egg? Ask then how and when to give her peanut.",
            ],
            watchFor: ["Not reaching for things, not making sounds, or a body that feels very stiff or very floppy."]
        ),
        GuideStage(
            id: "months-6-8", title: "Months 6–8", ageDays: 183...273,
            headline: "Food joins the log. Milk feeds and family routines still matter.",
            expectation: Expectation(sleepHours: 12...16),
            feeding: [
                // "Breast milk and/or infant formula continues to be the main source of nutrition for your child from 6 to 12 months." (CDC: food and feeding routines)
                "Breast milk or infant formula remains the main nutrition through the first year.",
                // "By 6 months: Your baby will consume 6 to 8 ounces (180–240 mL) at each of 4 or 5 feedings in 24 hours." (AAP: how much formula)
                "At 6 months, a bottle is often 6–8 oz (180–240 ml), 4 or 5 times a day. Watch hunger and fullness cues, and ask her clinician about amounts; Mina no longer sets a milk target.",
                vitaminD,
            ],
            diapers: ["Record changes from her usual wet and stool pattern; food can change stools."],
            sleep: [
                "The AASM sleep range for 4–12 months is 12–16 hours in 24 hours, including naps. Log nights and naps together.",
                "Follow her sleep cues and logged routine; Mina stops its newborn nap-window estimate at six months.",
                // "It is normal for a 6-month-old to wake up during the night and then go back to sleep after a few minutes."
                // https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/Getting-Your-Baby-to-Sleep.aspx
                "Waking at night and going back to sleep after a few minutes is normal at 6 months.",
            ],
            growth: ["Keep measurements dated so you can review the pattern with her clinician."],
            milestones: ["By 6 months: takes turns making sounds with you.", "By 6 months: reaches for a wanted toy.", "By 6 months: supports sitting by leaning on her hands."],
            checkups: [
                "Review the 6-month visit and upcoming 9-month developmental screening in Visits & vaccines.",
                // "the third doses of the following vaccines"; "seasonal influenza vaccine (flu shot) for children 6 months of age and older"; "getting their flu shot for the first time
                // may need two doses, given at least four weeks apart"
                // https://www.healthychildren.org/English/ages-stages/Your-Childs-Checkups/Pages/Your-Checkup-Checklist-6-months-old.aspx
                "6-month visit: the next doses of her first vaccines, and the first flu vaccine, which can take two doses at least 4 weeks apart. After that, one every year.",
                firstDentist,
            ],
            watchFor: olderWatchFor, startMonth: 6
        ),
        GuideStage(
            id: "months-9-11", title: "Months 9–11", ageDays: 274...364,
            headline: "More foods and more ways to play. Keep the details both parents need.",
            expectation: Expectation(sleepHours: 12...16),
            feeding: [
                "Keep breast milk or infant formula alongside foods through the first year.",
                // "At this age, give 3 meals and 2–3 snacks each day." (AAP: the 9-month checkup); "about 400 to 500 [calories] should come from breast milk or formula … roughly 24 ounces (720 mL) a day"
                // https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Sample-One-Day-Menu-for-an-8-to-12-Month-Old.aspx
                "About 3 meals and 2–3 snacks a day, with roughly 24 oz (720 ml) of breast milk or formula.",
                vitaminD,
            ],
            diapers: ["Compare with her own usual pattern rather than a newborn diaper quota."],
            sleep: [
                "12–16 hours per 24 hours, including naps, is the AASM range. Use the log to share her current routine.",
                // "Beginning in the second half of a child's first year, separation anxiety can cause many nights with disrupted sleep. During this stage (which can last for several months)"
                // https://www.healthychildren.org/English/healthy-living/sleep/Pages/separation-anxiety-and-sleeping.aspx
                "Missing you can wake her several times a night now, for months even. It's a stage.",
            ],
            // "By their first birthday, the average child has tripled their birth weight"
            // https://www.healthychildren.org/English/ages-stages/baby/Pages/Physical-Appearance-and-Growth-8-to-12-Months.aspx
            growth: ["By her first birthday, the average baby has tripled her birth weight.", "Measurements and dated notes help with the 9- and 12-month visits."],
            milestones: ["By 9 months: looks toward you when called by name.", "By 9 months: sits with no support.", "By 9 months: moves an object between her hands."],
            checkups: [
                "9-month developmental screening; plan the 12-month visit with her clinician.",
                // "should be screened for iron deficiencies starting at about 9 to 12 months for babies that mostly consume breast milk and 15 to 18 months for babies who mostly consume
                // infant formula" (AAP: iron and anemia, June 2026)
                "Ask when her iron is checked: from 9 to 12 months if she mostly has breast milk, from 15 to 18 if it's mostly formula.",
                firstDentist,
            ],
            watchFor: olderWatchFor, startMonth: 9
        ),
        GuideStage(
            id: "months-12-17", title: "Months 12–17", ageDays: 365...547,
            headline: "The first birthday changes the routine, not the family log.",
            expectation: Expectation(sleepHours: 11...14),
            feeding: [
                // "three meals and two snacks per day"; "the eating habits of toddlers are erratic and unpredictable from one day to the next"
                // https://www.healthychildren.org/English/ages-stages/toddler/nutrition/Pages/Feeding-and-Nutrition-Your-One-Year-Old.aspx
                "Three meals and two snacks a day. How much she eats can change a lot from one day to the next.",
                // The table for 12 to 24 months has 16 oz a day, 2 cups. "Children ages 12-24 months are advised to drink whole milk" (AAP: what to drink before 5)
                // "limit your child to no more than 24 ounces of milk a day. Milk is low in iron and can make children feel full" (AAP: iron and anemia)
                "Whole cow's milk can take the place of formula: about 16 oz (480 ml) a day, and no more than 24 oz (720 ml). More leaves less room for foods with iron. Nurse for as long as you both like.",
                // "completing the transition sometime between 12 and 18 months"
                // https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/Discontinuing-the-Bottle.aspx
                "Be done with bottles by 18 months.",
                // "with 600 IU (15 mcg) per day for children over one year" (AAP: vitamin D and iron)
                // "continue to give vitamin D drops (600 IU per day after age one) if taking less than 32 ounces of milk per day"
                // https://www.healthychildren.org/English/ages-stages/toddler/nutrition/Pages/Dietary-Supplements-for-Toddlers.aspx
                "Vitamin D: 600 IU a day from now on. That much milk doesn't give her all of it, so ask her pediatrician about drops.",
            ],
            diapers: ["Keep diaper logging when useful; record toilet learning in notes without a daily diaper target."],
            sleep: ["The AASM range for ages 1–2 is 11–14 hours per 24 hours, including naps."],
            // "during the entire second year, they'll probably add 3 to 5 pounds (1.4–2.3 kg)"
            // https://www.healthychildren.org/English/ages-stages/toddler/Pages/Physical-Appearance-and-Growth-Your-1-Year-Old.aspx
            growth: ["She grows more slowly now: 3–5 lb (1.4–2.3 kg) in the whole second year.", "Keep growth measurements and review them with her clinician. Mina's WHO girls' percentile tables end at 24 months."],
            milestones: ["By 1 year: waves goodbye.", "By 1 year: pulls herself up to stand.", "By 1 year: walks while holding furniture."],
            checkups: ["12- and 15-month visits; use Visits & vaccines to record completed care."],
            watchFor: olderWatchFor, startMonth: 12
        ),
        GuideStage(
            id: "months-18-23", title: "Months 18–23", ageDays: 548...729,
            headline: "Keep track of meals, sleep and the moments you want to remember.",
            expectation: Expectation(sleepHours: 11...14),
            feeding: [
                "Offer meals and snacks at regular times, with textures appropriate for her.",
                // As from her first birthday.
                "Whole milk until she's 2: about 16 oz (480 ml) a day, and no more than 24 oz (720 ml), from a cup.",
            ],
            diapers: ["Diapers remain available. Notes can record toilet routines or changes to discuss at a visit."],
            sleep: ["11–14 hours per 24 hours, including naps, is the AASM range for ages 1–2."],
            growth: ["Review her measurements over time with her clinician rather than treating a percentile as a diagnosis."],
            milestones: ["Save new words, play and movement in dated milestone notes. Use the CDC 18-month checklist with her clinician."],
            checkups: ["18-month developmental and autism screening; plan the 2-year visit."],
            watchFor: olderWatchFor, startMonth: 18
        ),
        GuideStage(
            id: "months-24-29", title: "Months 24–29", ageDays: 730...912,
            headline: "Two years of history, with room for today's routines.",
            expectation: Expectation(sleepHours: 11...14),
            feeding: [
                // "A 2-year-old should have three meals a day, with one to two snacks in between."
                // https://www.healthychildren.org/English/ages-stages/Your-Childs-Checkups/Pages/Your-Checkup-Checklist-24-Months-2-Years-Old.aspx
                "Three meals and one or two snacks a day. Keep them in Food, allergens attached to the entry, and any feeding concerns in notes.",
                // For 2 to 5 years: "16-24 oz/day", "children 2 and older nonfat (skim) or low-fat (1%) milk" (AAP: what to drink before 5)
                "From 2 on, low-fat (1%) or skim milk, 16–24 oz (480–720 ml) a day.",
            ],
            diapers: ["Use diapers or notes as useful during toilet learning; Mina has no diaper quota for toddlers."],
            sleep: ["11–14 hours per 24 hours, including naps, is the AASM range for two-year-olds."],
            // "grow an average of 2 1⁄2 inches (6 cm) annually and gain about 4 pounds (2 kg) each year"
            // https://www.healthychildren.org/English/ages-stages/toddler/Pages/Physical-Appearance-and-Growth-Your-2-Year-Od.aspx
            growth: ["She grows about 2.5 inches (6 cm) and gains about 4 lb (2 kg) a year now.", "Growth logging continues. Mina does not calculate percentiles beyond its 24-month tables; take measurements to her clinician."],
            milestones: ["By 2 years: combines at least two words.", "By 2 years: kicks a ball.", "By 2 years: eats using a spoon."],
            checkups: ["2-year visit and autism screening; 30-month developmental screening is next."],
            watchFor: olderWatchFor, startMonth: 24
        ),
        GuideStage(
            id: "months-30-35", title: "Months 30–35", ageDays: 913...1095,
            headline: "Meals, naps, words and play: a shared record through toddlerhood.",
            expectation: Expectation(sleepHours: 11...14),
            feeding: ["Use Food for meals and snacks. Use notes to share routines and questions between caregivers."],
            diapers: ["Record toilet learning in notes, with diapers still available whenever needed."],
            sleep: ["11–14 hours per 24 hours, including naps, is the AASM range until the third birthday."],
            growth: ["She grows about 2.5 inches (6 cm) and gains about 4 lb (2 kg) a year now.", "Save measurements for visits; percentiles are outside Mina's current table range."],
            milestones: ["By 30 months: follows an instruction with two steps.", "By 30 months: uses objects for pretend play.", "By 30 months: jumps with both feet leaving the ground."],
            checkups: ["30-month developmental screening, then the 3-year well-child visit."],
            watchFor: olderWatchFor, startMonth: 30
        ),
        GuideStage(
            id: "beyond-guide", title: "3 years & beyond", ageDays: 1096...Int.max,
            headline: "Her log keeps going. Age-specific guidance here covers birth to the third birthday.",
            expectation: Expectation(),
            feeding: ["Food, bottles and nursing remain available. Set any personal targets with her clinician."],
            diapers: ["Diapers and routine notes remain available."],
            sleep: ["Keep logging sleep and reviewing trends with her clinician; Mina sets no age-specific target here."],
            growth: ["Growth measurements stay in History; Mina's percentile tables stop at 24 months."],
            milestones: [], checkups: ["The 3-year visit is in Visits & vaccines. Plan further visits with her clinician."],
            watchFor: olderWatchFor, startMonth: 36
        ),
    ]
}

/// Calendar-based ages shared by app, widgets and the Foundation test harness.
enum ChildAge {
    /// What to save for a birthday picked here: a moment that is that same day
    /// on every phone. Midnight here is still the evening before further west;
    /// 10:30 UTC is one date from Hawaii to New Zealand. Where it isn't, and for
    /// a baby born today before it has come, midnight here has to do.
    ///
    /// Only for a day somebody picked on this phone. A birthday that was saved
    /// before, or comes from a backup, may be another place's midnight, and
    /// nothing in it tells which day was meant: it stays as it is.
    static func birthday(picked date: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: date)
        var utc = calendar
        utc.timeZone = .gmt
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: midnight)
        parts.hour = 10
        parts.minute = 30
        guard let everywhere = utc.date(from: parts), everywhere <= now, calendar.isDate(everywhere, inSameDayAs: midnight) else { return midnight }
        return everywhere
    }

    static func days(birthDate: Date, on date: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: birthDate), to: calendar.startOfDay(for: date)).day ?? 0
    }

    static func months(birthDate: Date, on date: Date, calendar: Calendar = .current) -> Double? {
        let birth = calendar.startOfDay(for: birthDate), today = calendar.startOfDay(for: date)
        guard today >= birth else { return nil }
        var whole = calendar.dateComponents([.month], from: birth, to: today).month ?? 0
        while let next = calendar.date(byAdding: .month, value: whole + 1, to: birth), next <= today { whole += 1 }
        guard let lower = calendar.date(byAdding: .month, value: whole, to: birth),
              let upper = calendar.date(byAdding: .month, value: whole + 1, to: birth) else { return nil }
        return Double(whole) + today.timeIntervalSince(lower) / upper.timeIntervalSince(lower)
    }

    /// "5 days old", "3 weeks, 2 days old", "4 months, 1 week old".
    static func description(birthDate: Date?, on date: Date = .now, calendar: Calendar = .current) -> String {
        guard let birthDate else { return "" }
        let days = Self.days(birthDate: birthDate, on: date, calendar: calendar)
        if days < 0 { return "Arriving soon" }
        if days == 0 { return "Born today" }
        if days < 7 { return Format.count(days, "day") + " old" }
        if days < 91 {
            let weeks = days / 7, rest = days % 7
            var text = Format.count(weeks, "week")
            if rest > 0 { text += ", " + Format.count(rest, "day") }
            return text + " old"
        }
        let birth = calendar.startOfDay(for: birthDate), today = calendar.startOfDay(for: date)
        let months = Int(Self.months(birthDate: birthDate, on: date, calendar: calendar) ?? 0)
        if months >= 12 {
            let years = months / 12, rest = months % 12
            return Format.count(years, "year") + (rest > 0 ? ", " + Format.count(rest, "month") : "") + " old"
        }
        let anchor = calendar.date(byAdding: .month, value: months, to: birth) ?? birth
        let weeks = (calendar.dateComponents([.day], from: anchor, to: today).day ?? 0) / 7
        var text = Format.count(months, "month")
        if weeks > 0 { text += ", " + Format.count(weeks, "week") }
        return text + " old"
    }
}
