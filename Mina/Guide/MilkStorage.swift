import Foundation

/// How long breast milk and formula keep, for "is this bottle still OK?" at 3 a.m. From the CDC's and
/// the AAP's pages in `sources`, whose words stand above each line. They don't agree on every number:
/// then it is the shortest one, and the others are named beside it. Pure, so it's tested.
enum MilkStorage {
    static let title = "How long milk keeps"

    // MARK: Any bottle

    // Breast milk: "REMEMBER: After feeding baby, toss out any milk left in the bottle within 1 hour." (AAP: how long a bottle can sit out); "This milk should be
    // discarded after 1 hour." (AAP: breastfeeding questions). Two hours in "use the leftover milk within 2 hours" (CDC: breast milk) and on AAP: freezing and refrigerating.
    // Formula: "within one hour from when feeding begins" (CDC: formula); "must be discarded within 1 hour after feeding it from the bottle to your baby" (AAP: water and formula)
    static let started = "Once she has drunk from a bottle, throw out what's left in it within 1 hour."
    // "Breast milk does not need to be warmed."; "Never thaw or heat breast milk in a microwave. Microwaving can destroy nutrients in breast milk and create hot spots, which can burn a baby's mouth.";
    // "Place the sealed container into a bowl of warm water or hold it under warm, but not hot, running water for a few minutes."; "putting a few drops on your wrist"; "Do not heat breast milk directly
    // on the stove or in the microwave." (CDC: breast milk); "Infant formula does not need to be warmed before feeding."; "never use a microwave"; "It should feel warm, not hot." (CDC: formula);
    // "NEVER heat prepared formula in a microwave or on the stove." (AAP: how long a bottle can sit out)
    static let warming = "Milk doesn't have to be warmed. If you do, stand the closed bottle in warm water or hold it under warm running water, and try a few drops on your wrist: warm, not hot. Never use a microwave or the stove. Hot spots can burn her mouth."

    // MARK: Breast milk

    // "At room temperature (77°F or colder) for up to 4 hours." (CDC: breast milk); "room temperature (up to 77°F or 25°C) for up to 4 hours, or up 6 to 8 hours if very cleanly expressed"
    // (AAP: freezing and refrigerating); 6 hours on AAP: breastfeeding questions
    static let breastRoom = "Just pumped, at room temperature: up to 4 hours, if the room is no warmer than 77°F (25°C)."
    // "In the refrigerator for up to 4 days."; "Do not store breast milk in the door of the refrigerator or freezer." (CDC: breast milk); "best stored in the back of the refrigerator (39°F or 4°C)";
    // "within 4 days" (AAP: freezing and refrigerating); "40°F or below" on CDC: storage questions, 5 days on AAP: breastfeeding questions
    static let breastFridge = "In the fridge: up to 4 days, at 39°F (4°C) or colder. Keep it at the back, not in the door."
    // "Once breast milk is brought to room temperature or warmed, use it within 2 hours." (CDC: breast milk)
    static let breastWarmed = "Warmed, or back at room temperature after the fridge or freezer: within 2 hours."
    // "If you thaw breast milk in the refrigerator, use it within 24 hours. Start counting the 24 hours when the breast milk is completely thawed"; "Never refreeze breast milk after it has thawed."
    // (CDC: breast milk); "it is best used within 24 hours, but may be used within 48-72 hours" (AAP: freezing and refrigerating)
    static let breastThawed = "Thawed in the fridge: within 24 hours, counted from when all of it is thawed. Never freeze it again."
    // "In the freezer for about 6 months is best; up to 12 months is acceptable." (CDC: breast milk); "0°F or below" (CDC: storage questions); "Up to 9 months (use within 6 months for best quality)"
    // (AAP: how long a bottle can sit out); "0°F or −18°C"; "store the milk in the back of the freezer, not the door"; 9 months, and 12 in a deep freezer (AAP: freezing and refrigerating)
    static let breastFreezer = "In the freezer: best within 6 months, at 0°F (−18°C) or colder, and at the back."
    // "Freeze breast milk if you will not be using it within 48-72 hours." (AAP: freezing and refrigerating); "within 4 days, freeze it right away" (CDC: breast milk);
    // "good for 4 days, but DON'T freeze it if you don't use it in that time frame. Toss it out." (AAP: how long a bottle can sit out)
    static let freezeSoon = "If she won't drink it in the next 2 to 3 days, freeze it right after pumping. After 4 days in the fridge, throw it out instead of freezing it."
    // "Always thaw the oldest breast milk first."; "putting the container in the refrigerator overnight, in warm or lukewarm water, or under lukewarm running water" (CDC: breast milk)
    static let oldestFirst = "Thaw the oldest first: in the fridge overnight, or in lukewarm water when she's waiting."
    // "It is best to cool freshly expressed milk before combining it with older, previously cooled or frozen milk."; "base the duration of storage on when the older milk was first stored"
    // (CDC: storage questions)
    static let mixing = "Cool fresh milk before you add it to cold milk, and count from when the older milk was stored."

    // "Breast milk can be stored in an insulated cooler with frozen ice packs for up to 24 hours when traveling. At your destination, use the milk right away, store it in the refrigerator, or freeze it."
    // (CDC: breast milk)
    static let onTheWay = "On the way, in an insulated cooler with frozen ice packs: up to 24 hours. Once there, use it, or put it in the fridge or freezer, right away."

    // MARK: Formula

    // "Prepared formula left at room temperature for more than 1 hour should be discarded." (AAP: formula-feeding questions); "within 2 hours of preparation" (CDC: formula, AAP: how long a bottle can
    // sit out); "If you do not plan to start feeding your baby with the prepared formula right away, put it in the refrigerator immediately." (CDC: Cronobacter)
    static let formulaRoom = "Mixed, at room temperature: within 1 hour. If she isn't drinking it yet, put it in the fridge right away."
    // "store the bottle in the fridge and use it within 24 hours" (CDC: formula); "Don't refrigerate leftover formula to save it for later."; "Throw out formula if you can't remember how long you have
    // kept it in the refrigerator." (CDC: Cronobacter)
    static let formulaFridge = "Mixed, in the fridge: within 24 hours, but never what is left from a feed. If you can't remember how long it has been there, throw it out."
    // "Open cans of formula should also be kept in the refrigerator. They should be covered and used within 24 hours." (AAP: formula-feeding questions); "An open container of ready-to-feed formula,
    // concentrated formula, or formula prepared from concentrated liquid formula, should be covered, refrigerated and discarded after 48 hours if not used." (AAP: water and formula)
    static let formulaOpened = "Ready-to-feed or liquid concentrate, opened: within 24 hours, covered and in the fridge."
    // "store in a cool, dry place with the lid tightly closed. Do not store it in the refrigerator."; "Most infant formulas need to be used within 1 month of opening the container. Confirm this by
    // checking the label." (CDC: formula)
    static let formulaPowder = "Powder, opened: within 1 month for most, so check the label. Keep it closed tightly, cool and dry, and not in the fridge."
    // "Never use formula after the "Use By" date on the container." (CDC: formula); "Do not freeze" (AAP: how long a bottle can sit out)
    static let formulaNever = "Don't freeze formula, and never use it after the “Use By” date."

    // MARK: If she drank it

    // "In infants under 1 year old, Cronobacter usually starts with a fever and poor feeding, excessive crying, or very low energy."; "Babies with these symptoms should be taken to a medical provider
    // as soon as possible." (CDC: Cronobacter infection)
    static let drankOldSeen = "After old or spoiled milk or formula, have her seen as soon as possible if she gets a fever, feeds poorly, cries far more than usual or has very little energy."
    // "Your child vomits or has diarrhea in the next 5 days", under "Call Your Doctor If"; "Weak immune system" and "eaten spoiled food", under "Contact Doctor Within 24 Hours" (AAP: spoiled food or drink)
    static let drankOldCall = "Call her pediatrician if she vomits or has diarrhea in the 5 days after it. With a weakened immune system, call within 24 hours in any case."
    // "Eating a spoiled food is often harmless. Sometimes, it can cause mild vomiting or diarrhea. Serious symptoms are rare."; "Curdled milk" is one of its examples (AAP: spoiled food or drink).
    // The page has no word on newborns, so under three months it isn't said.
    static let drankOldOften = "The AAP says that spoiled food or drink is often harmless for a child, and that serious symptoms are rare."

    // MARK: Born early, or ill

    // "If your baby was born prematurely or has other health conditions, reach out to your pediatrician for additional guidance." (AAP: how long a bottle can sit out);
    // "hospitals may have their own rules" (AAP: freezing and refrigerating)
    static let bornEarly = "If she was born early or has a health condition, ask her pediatrician how to store her milk. A hospital may have its own rules."
    // "Powdered infant formula is not sterile"; "Are younger than 2 months old. Were born prematurely, meaning before 37 weeks of pregnancy. Have a weakened immune system.";
    // "the formula must be mixed with very hot water"; "wait for the formula to cool first" (CDC: formula)
    static let powderNotSterile = "Powdered formula isn't sterile. If she is under 2 months old, was born before 37 weeks or has a weakened immune system, it has to be mixed with very hot water and then cooled: ask her pediatrician how."

    // MARK: The screen

    struct Section {
        let title: String
        let symbol: String
        let lines: [String]
    }

    private static let anyBottle = Section(title: "Any bottle", symbol: "clock.fill", lines: [started, warming])
    private static let breastMilk = Section(title: "Breast milk", symbol: "drop.fill", lines: [breastRoom, breastFridge, breastWarmed, breastThawed, breastFreezer, freezeSoon, oldestFirst, mixing, onTheWay])
    private static let formula = Section(title: "Formula", symbol: "waterbottle.fill", lines: [formulaRoom, formulaFridge, formulaOpened, formulaPowder, formulaNever])
    private static let early = Section(title: "Born early, or ill", symbol: "stethoscope", lines: [bornEarly, powderNotSterile])

    /// Whom to call for it, and only then, from three months on, that it is mostly harmless.
    static func ifSheDrankIt(months: Int) -> [String] { (months < 12 ? [drankOldSeen] : []) + [drankOldCall] + (months < 3 ? [] : [drankOldOften]) }

    /// The bottle she drank from first: it has the least time, and is the one in a parent's hand. Formula is
    /// for her first year, and what is said of newborns too.
    static func sections(months: Int) -> [Section] {
        let drankIt = Section(title: "If she drank old milk", symbol: "phone.fill", lines: ifSheDrankIt(months: months))
        return months < 12 ? [anyBottle, breastMilk, formula, drankIt, early] : [anyBottle, breastMilk, drankIt]
    }

    /// In the order they are on the screen.
    static let all = sections(months: 3).flatMap(\.lines)

    /// Without a birthday she may be a newborn.
    static func months(birthDate: Date?, on date: Date = .now) -> Int { birthDate.flatMap { ChildAge.months(birthDate: $0, on: date) }.map { Int($0) } ?? 0 }

    /// On the Guide's first screen: from her second birthday few still pump, and those who do have it in the sheet.
    static func isInGuide(months: Int) -> Bool { months < 24 }

    static func detail(months: Int) -> String { (months < 12 ? "Breast milk and formula" : "Breast milk") + ": out, in the fridge and frozen" }

    static let sources: [(title: String, url: String)] = [
        ("CDC: breast milk", "https://www.cdc.gov/breastfeeding/breast-milk-preparation-and-storage/handling-breastmilk.html"),
        ("CDC: storage questions", "https://www.cdc.gov/breastfeeding/php/guidelines-recommendations/faqs.html"),
        ("CDC: formula", "https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/preparation-and-storage.html"),
        ("CDC: Cronobacter", "https://www.cdc.gov/cronobacter/prevention/index.html"),
        ("CDC: Cronobacter infection", "https://www.cdc.gov/cronobacter/about/index.html"),
        ("AAP: how long a bottle can sit out", "https://www.healthychildren.org/English/tips-tools/ask-the-pediatrician/Pages/how-long-can-baby-bottles-sit-at-room-temperature.aspx"),
        ("AAP: freezing and refrigerating", "https://www.healthychildren.org/English/ages-stages/baby/breastfeeding/Pages/Storing-and-Preparing-Expressed-Breast-Milk.aspx"),
        ("AAP: breastfeeding questions", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Breast-Feeding+Questions"),
        ("AAP: water and formula", "https://www.healthychildren.org/English/ages-stages/baby/formula-feeding/Pages/How-to-Safely-Prepare-Formula-with-Water.aspx"),
        ("AAP: formula-feeding questions", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Bottle-Feeding+(Formula)+Questions"),
        ("AAP: spoiled food or drink", "https://www.healthychildren.org/English/tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom=Swallowed+Harmless+Substance"),
    ]
}
