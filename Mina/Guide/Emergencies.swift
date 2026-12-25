import Foundation

/// When to call, and whom. Each line is what the American Academy of Pediatrics
/// says on the page it names, in plainer words; the sentence it comes from is above it.
/// For bites, eyes, crushed fingers, arms and legs, and a bead in her nose it is the CDC
/// and medical journals: they write for adults or for doctors, and what they send to a
/// doctor is under "now" here, as none of them says how long a parent may take.
/// Change one only with that page open. What the page tells a parent to do is here only
/// where calling alone would be wrong or half of it, close to its words. There is no dose,
/// CPR or help for choking, and nothing says to wait.
/// The words and numbers are for the US; `HelpRegion` turns them into anyone else's.
/// Pages read December 24 and 25, 2026.
enum Emergencies {
    struct Line: Equatable {
        let text: String
        let sources: [Source]
    }

    /// Whom to call, the most urgent first. Every topic keeps this order, so it
    /// is learned once. Its lines finish the sentence the title starts.
    enum Step: Int {
        case call911, firstThenPoisonControl, emergencyDepartment, poisonControl, pediatrician, whatToDo

        var title: String {
            switch self {
            case .call911: "Call 911 if"
            case .firstThenPoisonControl: "Do this first, then call Poison Control"
            case .emergencyDepartment: "Go to a hospital emergency department now if"
            case .poisonControl: "Call Poison Control now if"
            case .pediatrician: "Call her pediatrician or get care now if"
            case .whatToDo: "What to do"
            }
        }
    }

    struct Group {
        let step: Step
        let title: String
        let lines: [Line]

        init(step: Step, title: String? = nil, lines: [Line]) {
            self.step = step
            self.title = title ?? step.title
            self.lines = lines
        }
    }

    struct Topic: Identifiable {
        let id: String
        var title: String
        /// Under its title in the list to tap, where the title alone doesn't say what is in it.
        var hint: String? = nil
        /// Read before anything else, where the page has one sentence that covers the rest.
        var summary: Line? = nil
        var groups: [Group]

        var lines: [Line] { (summary.map { [$0] } ?? []) + groups.flatMap(\.lines) }
        /// As it's read out loud, without the headings to look at.
        var aloud: [String] { ["\(title)."] + (summary.map { [$0.text] } ?? []) + groups.flatMap { ["\($0.title):"] + $0.lines.map(\.text) } }
        var callsPoisonControl: Bool { groups.contains { $0.step == .poisonControl || $0.step == .firstThenPoisonControl } }

        /// With only the lines asked about, and every reason to call 911 if `keeping911`.
        func showing(keeping911: Bool, _ isAskedAbout: (Line) -> Bool) -> Topic {
            var topic = self
            topic.groups = groups
                .map { group in keeping911 && group.step == .call911 ? group : Group(step: group.step, lines: group.lines.filter(isAskedAbout)) }
                .filter { !$0.lines.isEmpty }
            return topic
        }

        func written(for region: HelpRegion) -> Topic {
            func line(_ line: Line) -> Line { Line(text: region.text(line.text), sources: line.sources) }
            var topic = self
            topic.title = region.text(title)
            topic.summary = summary.map(line)
            topic.groups = groups.map { Group(step: $0.step, title: region.text($0.title), lines: $0.lines.map(line)) }
            return topic
        }
    }

    /// A number to tap. The phone asks before it dials.
    struct Call: Equatable {
        let title: String
        let url: String

        static let emergency = Call(title: "Call 911", url: "tel:911")
        static let poisonControl = Call(title: "Call Poison Control: 1-800-222-1222", url: "tel:18002221222")
    }

    /// Whose page it is, as named under the lines.
    enum Publisher: String, CaseIterable {
        case aap = "American Academy of Pediatrics", cdc = "CDC", journals = "medical journals"
    }

    /// Under the lines of these topics, where the links are not.
    static func credit(for topics: [Topic]) -> String {
        let sources = topics.flatMap(\.lines).flatMap(\.sources).map(\.publisher)
        let names = Publisher.allCases.filter { sources.contains($0) }.map(\.rawValue)
        guard names.count > 1, let last = names.last else { return "Source: \(names.first ?? Publisher.aap.rawValue)." }
        return "Sources: \(names.dropLast().joined(separator: ", ")) and \(last)."
    }

    enum Source: CaseIterable {
        case ems, needs911, newborn, head, poison, medicineSafety, medicineAmount, harmless, object, waterBeads, burn
        case dogs, cats, rabies, eyeAtWork, eyeInjury, scratchedEye, fingertip, nail, limp, elbow, pulledElbow, nose, earAndNose

        var publisher: Publisher {
            switch self {
            case .ems, .needs911, .newborn, .head, .poison, .medicineSafety, .medicineAmount, .harmless, .object, .waterBeads, .burn: .aap
            case .dogs, .cats, .rabies, .eyeAtWork: .cdc
            case .eyeInjury, .scratchedEye, .fingertip, .nail, .limp, .elbow, .pulledElbow, .nose, .earAndNose: .journals
            }
        }

        var title: String {
            switch self {
            case .ems: "AAP: when to call emergency services"
            case .needs911: "AAP: when your child needs emergency services"
            case .newborn: "AAP: signs of illness in a newborn"
            case .head: "AAP: head injury"
            case .poison: "AAP: poisoning, and swallowed batteries"
            case .medicineSafety: "AAP: medicine safety"
            case .medicineAmount: "AAP: fever and pain medicine"
            case .harmless: "AAP: swallowed substances"
            case .object: "AAP: swallowed objects"
            case .waterBeads: "AAP: water beads"
            case .burn: "AAP: burns"
            case .dogs: "CDC: dogs, and what to do about a bite"
            case .cats: "CDC: cats, and what to do about a bite or scratch"
            case .rabies: "CDC: rabies"
            case .eyeAtWork: "CDC: eye injuries at work"
            case .eyeInjury: "Community Eye Health: eye injuries"
            case .scratchedEye: "Cureus: a scratched eye"
            case .fingertip: "Paediatrics & Child Health: crushed fingertips"
            case .nail: "Canadian Family Physician: injured nails"
            case .limp: "Missouri Medicine: a child who limps"
            case .elbow: "Open Orthopaedics Journal: elbow injuries"
            case .pulledElbow: "Western Journal of Emergency Medicine: a pulled elbow"
            case .nose: "Open Access Emergency Medicine: objects in the nose"
            case .earAndNose: "Children: objects in the ear, nose and throat"
            }
        }

        var url: String {
            let site = "https://www.healthychildren.org/English/", checker = site + "tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom="
            let cdc = "https://www.cdc.gov/", journals = "https://pmc.ncbi.nlm.nih.gov/articles/"
            switch self {
            case .ems: return site + "health-issues/injuries-emergencies/Pages/When-to-Call-Emergency-Medical-Services-EMS.aspx"
            case .needs911: return site + "health-issues/injuries-emergencies/Pages/When-Your-Child-Needs-Emergency-Medical-Services.aspx"
            case .newborn: return checker + "Newborn+Illness+-+How+to+Recognize"
            case .head: return checker + "Head+Injury"
            case .poison: return site + "safety-prevention/all-around/Pages/Poison-Prevention.aspx"
            case .medicineSafety: return site + "safety-prevention/at-home/medication-safety/Pages/Medication-Safety-Tips.aspx"
            case .medicineAmount: return site + "safety-prevention/at-home/medication-safety/Pages/Fever-and-Pain-Medicines-How-Much-to-Give.aspx"
            case .harmless: return checker + "Swallowed+Harmless+Substance"
            case .object: return checker + "Swallowed+Foreign+Object"
            case .waterBeads: return site + "safety-prevention/at-home/Pages/Water-Beads-Harmful.aspx"
            case .burn: return checker + "Burn"
            case .dogs: return cdc + "healthy-pets/about/dogs.html"
            case .cats: return cdc + "healthy-pets/about/cats.html"
            case .rabies: return cdc + "rabies/prevention/index.html"
            case .eyeAtWork: return cdc + "niosh/docs/2022-136/2022-136.pdf"
            case .eyeInjury: return journals + "PMC3888392/"
            case .scratchedEye: return journals + "PMC12981202/"
            case .fingertip: return journals + "PMC4758423/"
            case .nail: return journals + "PMC10498896/"
            case .limp: return journals + "PMC6139944/"
            case .elbow: return journals + "PMC5721346/"
            case .pulledElbow: return journals + "PMC6404703/"
            case .nose: return journals + "PMC5683766/"
            case .earAndNose: return journals + "PMC8774108/"
            }
        }
    }

    // MARK: Whom to call

    // "If you're not sure what's wrong, but you believe your child is in danger, call 911. The operator
    // will ask questions and guide you through the next steps in finding the care your child may need."
    // "Always be prepared to tell the EMS dispatcher your exact location."
    static let ifInDanger = "If you think she's in danger, call 911, even if you're not sure what's wrong. The operator will ask questions and guide you. Be ready to say exactly where you are."

    /// What the Guide's own card for this says.
    static let detail = "When to call 911 or Poison Control"

    // MARK: What happened

    /// Until she is a month old, the signs of illness in a newborn come first.
    /// A baby with no birthday yet may be one.
    static func isFirstMonth(ageDays: Int?) -> Bool { (ageDays ?? 0) < 31 }

    static func topics(ageDays: Int?, in region: HelpRegion) -> [Topic] {
        let topics = topics.map { $0.written(for: region) }
        return isFirstMonth(ageDays: ageDays) ? topics.filter { $0.id == "newborn" } + topics.filter { $0.id != "newborn" } : topics
    }

    /// For a medicine she may have been given twice: what is below about too much of
    /// one, and about not being sure. Whether twice is too much is not for Mina to say.
    static func twice(in region: HelpRegion) -> Topic {
        let lines = topics.first { $0.id == "poison" }?.showing(keeping911: true) { !Set($0.sources).isDisjoint(with: [.medicineAmount, .harmless]) }
        return Topic(id: "twice", title: "If she had it twice", groups: lines?.groups ?? []).written(for: region)
    }

    /// Said where a temperature is typed as well.
    // "Low temperature less than 96.8° F (36.0° C) rectally that does not go up with warming"
    static let lowTemperature = Line(text: "Her rectal temperature is below 96.8°F (36.0°C) and doesn't come up with warming.", sources: [.newborn])

    static let topics: [Topic] = [
        Topic(id: "breathing", title: "Trouble breathing, or blue or gray lips", groups: [
            Group(step: .call911, lines: [
                // "Call emergency medical services immediately for any of the following: … Difficulty breathing"; "call 911 immediately if your child or teen: Can't breathe"
                Line(text: "She can't breathe, or has trouble breathing.", sources: [.ems, .needs911]),
                // "Skin or lips that look blue, purple or gray"
                Line(text: "Her skin or lips look blue, purple or gray.", sources: [.ems]),
                // "Chokes on something you can't get loose"
                Line(text: "She's choking on something you can't get loose.", sources: [.needs911]),
            ]),
        ]),
        Topic(id: "seizure", title: "A seizure", groups: [
            Group(step: .call911, lines: [
                // "Has a seizure"; "Rhythmic jerking of arms and legs and a loss of responsiveness (seizure)"
                Line(text: "She has a seizure. It can look like her arms and legs jerking in a rhythm while she doesn't respond.", sources: [.needs911, .ems]),
            ]),
            Group(step: .whatToDo, lines: [
                // "If your child is having a seizure, carefully place them on the floor with their head and body turned to the side. Do not put anything in their mouth."
                Line(text: "Carefully place her on the floor, with her head and body turned to the side. Don't put anything in her mouth.", sources: [.needs911]),
            ]),
        ]),
        Topic(id: "unresponsive", title: "Not waking up, or not responding", groups: [
            Group(step: .call911, lines: [
                // "Unresponsive, unconscious"; "Can't wake up"
                Line(text: "She's unconscious, doesn't respond or can't be woken.", sources: [.ems, .newborn]),
                // "Decreased alertness"; "Decreasing responsiveness"
                Line(text: "She's less alert than usual, or responds less and less.", sources: [.ems]),
                // "Call 911 Now … Not moving or very weak"
                Line(text: "In her first month, she isn't moving or is very weak.", sources: [.newborn]),
            ]),
        ]),
        Topic(id: "head", title: "A fall or a hit to the head", groups: [
            Group(step: .call911, lines: [
                // "Loses consciousness"; "Has a seizure"; "Hard to wake up"; "Head injury and/or: decrease in level of alertness; confusion; …"
                Line(text: "She passes out, has a seizure, is hard to wake or less alert, or seems confused.", sources: [.needs911, .head, .ems]),
                // "… headache; vomiting; irritability; difficulty walking"
                Line(text: "She's vomiting or irritable, or has a headache.", sources: [.ems]),
                // "difficulty walking"; "Not moving neck normally"; "Walking not steady or weakness of arms/legs present now"
                Line(text: "She has a weak arm or leg, or can't walk or move her neck as usual.", sources: [.ems, .head]),
                // "Major bleeding that can't be stopped"
                Line(text: "She's bleeding a lot and you can't stop it.", sources: [.head]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "Severe headache or crying that won't stop"
                Line(text: "Her crying won't stop.", sources: [.head]),
                // "Had confused talking, slurred speech, unsteady walking or weakness of arms/legs but fine now"
                Line(text: "She was confused, unsteady or weak, even if she's fine now.", sources: [.head]),
                // "Injury caused by high speed (car crash)"
                Line(text: "It happened at high speed, such as in a car crash.", sources: [.head]),
            ]),
            Group(step: .pediatrician, lines: [
                // "Call Doctor or Seek Care Now: Age less than 1 year old"
                Line(text: "She's under 1 year old, after any head injury.", sources: [.head]),
                // "Fall from a dangerous height"; "Blow from hard object"
                Line(text: "She fell from a dangerous height, or was hit by something hard.", sources: [.head]),
                // "Large dent in skull"; "Large swelling (larger than 1 inch or 2.5 cm)"
                Line(text: "She has a large dent in her skull, or a swelling larger than 1 inch (2.5 cm).", sources: [.head]),
            ]),
        ]),
        Topic(id: "battery", title: "A button battery", groups: [
            Group(step: .emergencyDepartment, lines: [
                // "If your child has swallowed a button-cell battery or a battery is lodged in their nose, ear, or throat, seek treatment in a hospital
                // emergency department immediately."; "Button battery (saw or suspect child swallowed)"; "Serious tissue damage can occur in as little as 2 hours."
                Line(text: "She swallowed a button battery, or you think she did. It can do serious damage in as little as 2 hours.", sources: [.poison, .object]),
                Line(text: "A battery is stuck in her nose, ear or throat.", sources: [.poison]),
            ]),
        ]),
        Topic(id: "swallowed", title: "A magnet or another object she swallowed", groups: [
            Group(step: .call911, lines: [
                // "Call 911 Now: Trouble breathing"
                Line(text: "She has trouble breathing.", sources: [.object]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "Go to ER Now … Magnet (saw or suspect child swallowed it)"
                Line(text: "She swallowed a magnet, or you think she did.", sources: [.object]),
                // "Sharp or pointed object"
                Line(text: "It's sharp or pointed.", sources: [.object]),
                // "Symptoms of blocked esophagus. These include: can't swallow like normal, drooling, spitting, gagging, or vomiting."
                Line(text: "She can't swallow as usual, or is drooling, spitting, gagging or vomiting.", sources: [.object]),
            ]),
            Group(step: .pediatrician, lines: [
                // "If you suspect your child swallowed water beads or put them into their ears, seek treatment right away."
                Line(text: "You suspect a water bead, swallowed or in her ear. Get her treated right away.", sources: [.waterBeads]),
                // "Call Doctor or Seek Care Now … Age less than 2 years old"
                Line(text: "She's under 2 years old, whatever the object is.", sources: [.object]),
                // "Object is 1 or more inches (25 mm) across and no symptoms"
                Line(text: "It's 1 inch (2.5 cm) or more across.", sources: [.object]),
                // "Contact Doctor Within 24 Hours: All swallowed coins and no symptoms"; "Coins … Call your child's doctor to be sure." Under "now", as for a blister below.
                Line(text: "It's a coin. Call to be sure.", sources: [.object]),
            ]),
        ]),
        Topic(id: "nose", title: "Something in her ear or nose", groups: [
            Group(step: .call911, lines: [
                // "Call emergency medical services immediately for any of the following: … Difficulty breathing"
                Line(text: "She has trouble breathing.", sources: [.ems]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "or a battery is lodged in their nose, ear, or throat, seek treatment in a hospital emergency department immediately."
                Line(text: "It's a battery, or could be one.", sources: [.poison]),
            ]),
            Group(step: .pediatrician, lines: [
                // "If you suspect your child swallowed water beads or put them into their ears, seek treatment right away."; "Beans can get swollen in the nasal cavity and
                // cause pressure on the adjacent nasal mucosa, and may result in septal necrosis, infection, or perforation."
                Line(text: "It's a water bead, or a bean or a pea. These swell, so get her treated right away.", sources: [.waterBeads, .earAndNose]),
                // "These children show either atypical symptoms, such as crying, … or no symptoms at all"
                Line(text: "Anything else is in there, even if it doesn't bother her.", sources: [.earAndNose, .nose]),
                // "A child with unilateral foul smelling nasal discharge is pathognomonic of a retained NFB."
                Line(text: "One side of her nose runs and smells bad. Something may be in it.", sources: [.nose]),
            ]),
            Group(step: .whatToDo, lines: [
                // "The removal of NFBs should only be performed by experienced medical personnel as the child with NFBs usually allows only one or two attempts."; "each failure makes subsequent attempts harder"
                Line(text: "Don't try to get it out yourself. Each try that fails makes the next one harder.", sources: [.nose]),
            ]),
        ]),
        Topic(id: "poison", title: "Medicine, cleaning products or other poisons", groups: [
            Group(step: .call911, lines: [
                // "If your child is unconscious, not breathing, having seizures or other worrisome symptoms from possible poison contact or ingestion, call 911"
                Line(text: "She's unconscious, not breathing, having a seizure or has other worrying symptoms.", sources: [.medicineSafety, .poison]),
            ]),
            Group(step: .poisonControl, lines: [
                // "If your child swallows something that could be toxic, call 1-800-222-1222 for immediate help, even if they show no signs or symptoms of sickness."
                Line(text: "She swallowed something that could be poisonous, such as a medicine or a cleaning product, even if she shows no signs of it: 1-800-222-1222.", sources: [.needs911]),
                // "Your child swallowed something and you are not sure it is harmless."
                Line(text: "You're not sure that what she swallowed is harmless.", sources: [.harmless]),
                // "If you think your child has taken too much of this or any medicine, call poison control"; "Medicines meant for someone else"
                Line(text: "You think she had too much of any medicine, or one meant for someone else.", sources: [.medicineAmount, .needs911]),
            ]),
            Group(step: .whatToDo, lines: [
                // "Take the item away from the child, and have the child spit out any remaining substance. Do not make your child vomit. Do not use syrup of ipecac."
                Line(text: "Take it away from her, and have her spit out what's left. Don't make her vomit. Don't give her syrup of ipecac.", sources: [.poison]),
                // "Have the package of what your child swallowed in hand when you call."
                Line(text: "Have the package in your hand when you call.", sources: [.needs911]),
            ]),
        ]),
        Topic(id: "contact", title: "Poison in her eye, on her skin, or breathed in", groups: [
            Group(step: .call911, lines: [
                // "… from possible poison contact or ingestion, call 911"
                Line(text: "She's unconscious, not breathing, having a seizure or has other worrying symptoms.", sources: [.medicineSafety, .poison]),
            ]),
            Group(step: .firstThenPoisonControl, lines: [
                // "Flush the child's eye by holding the eyelid open and pouring a steady stream of room temperature water into the inner corner for 15 minutes."
                Line(text: "In her eye: hold the eyelid open and pour a steady stream of room-temperature water into the inner corner for 15 minutes.", sources: [.poison]),
                // "Remove the child's clothes and rinse the skin with lukewarm water for at least 15 minutes."
                Line(text: "On her skin: take off her clothes and rinse the skin with lukewarm water for at least 15 minutes.", sources: [.poison]),
                // "Take the child outside or into fresh air immediately."
                Line(text: "Poisonous fumes: take her outside or into fresh air immediately.", sources: [.poison]),
            ]),
        ]),
        Topic(id: "eye", title: "Something in her eye, or a hurt eye", groups: [
            Group(step: .emergencyDepartment, lines: [
                // "Get medical help for cuts, punctures, and objects in the eyes"; penetrating injury: "Refer to an eye unit immediately"
                Line(text: "Something sharp went into it, or is stuck in it.", sources: [.eyeAtWork, .eyeInjury]),
                // "an irregular or peaked pupil, corneal infiltrates, hyphema, hypopyon, or marked vision loss, all of which warrant urgent ophthalmologic consultation"
                Line(text: "There's blood in the colored part, the pupil isn't round, or she can't see well.", sources: [.scratchedEye]),
            ]),
            Group(step: .pediatrician, lines: [
                // "delayed diagnosis or inappropriate management can result in serious complications, including infectious keratitis, corneal ulceration, and permanent vision loss"
                Line(text: "It was scratched, poked or hit.", sources: [.scratchedEye, .eyeInjury]),
                // "Refer if the foreign body cannot be removed"; "or the eye becomes more painful"
                Line(text: "Something in it won't rinse out, or it still hurts.", sources: [.eyeInjury]),
            ]),
            Group(step: .whatToDo, lines: [
                // "Wash any loose foreign body away with clean water."; "If small dust particles or chemicals get in your eye, … Rinse with clean water"
                Line(text: "Something loose, such as sand: rinse it out with clean water.", sources: [.eyeInjury, .eyeAtWork]),
                // "objects in the eyes such as metal slivers, … or wood shavings. Do not wash out your eyes or try to remove objects yourself."
                Line(text: "Something stuck in it: don't rinse the eye, and don't try to take it out.", sources: [.eyeAtWork]),
                // "Do not rub your eyes if injured by small particles"; "Be very careful not to press on the eye"
                Line(text: "Don't let her rub it, and don't press on it.", sources: [.eyeAtWork, .eyeInjury]),
                // "Flush the child's eye by holding the eyelid open and pouring a steady stream of room temperature water into the inner corner"
                Line(text: "For a cleaning product or another chemical, rinse it now, as “Poison in her eye” says.", sources: [.poison]),
            ]),
        ]),
        Topic(id: "burn", title: "A burn", groups: [
            Group(step: .call911, lines: [
                // "Deep and/or large cut or burn"
                Line(text: "The burn is deep or large.", sources: [.ems]),
                // "Hard to wake up"; "Acts or talks confused"
                Line(text: "She's hard to wake, or seems confused.", sources: [.burn]),
                // "Trouble breathing with burn to the face"; "Trouble breathing after being near fire, smoke or fumes"
                Line(text: "She has trouble breathing after a burn to her face, or after being near fire, smoke or fumes.", sources: [.burn]),
                // "Has a serious skin burn or escapes a burning room in a closed space"
                Line(text: "She got out of a burning room in a closed space.", sources: [.needs911]),
            ]),
            Group(step: .pediatrician, lines: [
                // "Call Doctor or Seek Care Now: Eye or eyelid burn"; "Burn goes all the way around an arm or leg"
                Line(text: "It's on her eye or eyelid, or goes all the way around an arm or leg.", sources: [.burn]),
                // "Center of the burn is white or charred"; "Electrical burn"; "Chemical burn"
                Line(text: "It's white or charred in the middle, or came from electricity or a chemical.", sources: [.burn]),
                // "Contact Doctor Within 24 Hours: Blister is present." Under "now" here, as no line gives her parents time to wait.
                Line(text: "It blisters.", sources: [.burn]),
                // "You think your child has a serious burn"
                Line(text: "You think it's serious.", sources: [.burn]),
            ]),
        ]),
        Topic(id: "bite", title: "A bite or scratch from an animal", groups: [
            Group(step: .call911, lines: [
                // "Is bleeding and you can't stop it"; "Bleeding that cannot be stopped"
                Line(text: "She's bleeding and you can't stop it.", sources: [.needs911, .ems]),
            ]),
            Group(step: .pediatrician, lines: [
                // "for deep wounds. Seek medical attention right away."; "Serious wounds are characterized by uncontrolled bleeding, extreme pain, and loss of function."
                Line(text: "It's deep, hurts a lot, or she can't use that part of her body as usual.", sources: [.dogs]),
                // "you must get medical help right away"; "If you've been in contact with any wildlife or unfamiliar animals, particularly if you've been bitten or scratched"; "You don't know if the dog has been vaccinated against rabies."
                Line(text: "The animal is wild, a stray or one you don't know, or may not have had its rabies shots.", sources: [.rabies, .dogs]),
                // "Germs can be spread from dog bites and scratches, even if the wound does not seem deep or serious."; "about 20-80% of reported cat bites and scratches become infected"
                Line(text: "It broke her skin, even if it looks small. Bites and scratches get infected.", sources: [.dogs, .cats]),
                // "Infected wounds may be red, painful, or swollen, or cause a fever."; "The wound becomes red, painful, warm or swollen."
                Line(text: "It turns red, warm, swollen or more painful, or she gets a fever.", sources: [.dogs, .cats]),
            ]),
            Group(step: .whatToDo, lines: [
                // "Wash any wounds immediately with soap and water for 15 minutes to flush out any virus."
                Line(text: "Wash it right away with soap and water, for 15 minutes.", sources: [.rabies]),
                // "Apply pressure with a clean, dry cloth to stop the bleeding for deep wounds."
                Line(text: "If it's deep, press on it with a clean, dry cloth to stop the bleeding.", sources: [.dogs]),
                // "Let the healthcare provider know that you were bitten by a dog."; "If possible, contact the owner and ensure the animal has a current rabies vaccination."
                Line(text: "Say what animal it was, and ask its owner about its rabies shots.", sources: [.dogs]),
            ]),
        ]),
        Topic(id: "finger", title: "Fingers shut in a door, or crushed", groups: [
            Group(step: .call911, lines: [
                // "Is bleeding and you can't stop it"; "Bleeding that cannot be stopped"
                Line(text: "She's bleeding and you can't stop it.", sources: [.needs911, .ems]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "significant injuries should be assessed and treated in the emergency department"; in the table, beside "Laceration": "ED assessment, laceration repair"
                // "More severe nail bed injuries can have fragmentation or avulsion of the nail bed. … These injuries should urgently be referred to the ED for repair"
                Line(text: "The skin is split, or the nail is torn, loose or off.", sources: [.fingertip, .nail]),
                // In the table, beside "Tuft fracture", "Articular fracture" and "Loss with bone exposed": "ED assessment"
                Line(text: "The finger is bent or may be broken, a bone shows, or the tip is off.", sources: [.fingertip]),
            ]),
            Group(step: .pediatrician, lines: [
                // "Note that 50% of nail bed injuries have an accompanying DP fracture."
                Line(text: "There's blood under the nail. The bone may be broken as well.", sources: [.nail]),
                // The table has "First aid" alone only beside "No injury".
                Line(text: "It's swollen or bruised, or still hurts.", sources: [.fingertip]),
            ]),
        ]),
        Topic(id: "limb", title: "Won't use an arm, or stand on a leg", groups: [
            Group(step: .call911, lines: [
                // "Head injury and/or: … difficulty walking"; "Walking not steady or weakness of arms/legs present now"
                Line(text: "She hit her head too, and an arm or leg is weak or she can't walk as usual.", sources: [.ems, .head]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "Septic arthritis is a medical emergency, which if not addressed promptly may lead to damage within one to two days."; "usually febrile with inability or refusal to ambulate"; "The involved joint is warm, swollen, and erythematous"
                Line(text: "She has a fever, or a joint is red, warm or swollen.", sources: [.limp]),
                // "a grossly swollen, bruised, painful elbow, often with significant deformity and a refusal to move the affected limb"; "requiring immediate operative intervention. This is still the case … if the fracture is open"
                Line(text: "The arm or leg is bent out of shape or very swollen, or a bone shows.", sources: [.elbow]),
                // "If the hand is pulseless and poorly perfused urgent closed reduction (within 2 hours) … is indicated"; "clinically the hand appears warm and pink … and hence is evidently well perfused"
                Line(text: "The hand of a hurt arm is cold or pale.", sources: [.elbow]),
            ]),
            Group(step: .pediatrician, lines: [
                // "Is the child unable to bear weight or is the child holding the affected joint in a fixed position are important questions to address and are signs of more serious issues."
                Line(text: "She won't stand or walk on a leg, even if she didn't fall.", sources: [.limp]),
                // "“pulling the child along by the hand” … when the child develops sudden pain, begins crying and stops using their arm"; "over half of such injuries are actually self-induced or spontaneous"
                Line(text: "She won't use an arm. A pull on her hand can do it, and so can something nobody saw.", sources: [.elbow, .pulledElbow]),
            ]),
        ]),
        Topic(id: "other", title: "Other reasons to call 911", hint: "Bleeding, allergic reaction, underwater, vomiting blood, dehydrated, a rash that spreads fast", groups: [
            Group(step: .call911, lines: [
                // "Is bleeding and you can't stop it"; "Bleeding that cannot be stopped"
                Line(text: "She's bleeding and you can't stop it.", sources: [.needs911, .ems]),
                // "Has a serious allergic reaction"
                Line(text: "She has a serious allergic reaction.", sources: [.needs911]),
                // "Is found unresponsive after being underwater"
                Line(text: "She's found unresponsive after being underwater.", sources: [.needs911]),
                // "Vomiting blood"; "Significant blood in stools"
                Line(text: "She vomits blood, or has a lot of blood in her stool.", sources: [.ems]),
                // "Significant dehydration with signs and symptoms like sunken eyes, not making tears or urinating, lethargy"
                Line(text: "She's very dehydrated: sunken eyes, no tears, not peeing, or lethargic.", sources: [.ems]),
                // "Rapid onset or quickly spreading purple or red rash"; "Severe stiff neck, headache and fever"
                Line(text: "She has a purple or red rash that comes on or spreads fast, or a severe stiff neck with a headache and fever.", sources: [.ems]),
            ]),
        ]),
        // "If how your baby looks or acts changes and it's not normal, call now."
        Topic(id: "newborn", title: "Signs she's ill, in her first month", summary: Line(text: "If how she looks or acts changes and it's not normal, call now.", sources: [.newborn]), groups: [
            Group(step: .call911, lines: [
                // "Can't wake up"
                Line(text: "She can't be woken.", sources: [.newborn]),
                // "Not moving or very weak"
                Line(text: "She isn't moving, or is very weak.", sources: [.newborn]),
                // "New moaning or grunting noises with each breath"
                Line(text: "She has started to moan or grunt with each breath.", sources: [.newborn]),
                // "Bluish (or gray) lips, tongue or face now"
                Line(text: "Her lips, tongue or face look blue or gray.", sources: [.newborn]),
            ]),
            Group(step: .emergencyDepartment, lines: [
                // "Vomiting bile (green color)"
                Line(text: "Her vomit is green.", sources: [.newborn]),
                // "Change in muscle tone (decreased or floppy)"; "Decreased movement"
                Line(text: "She's floppy, or moves less than before.", sources: [.newborn]),
                // "Weak suck or can't suck for very long"
                Line(text: "Her suck is weak, or she can't suck for very long.", sources: [.newborn]),
                // "Change in cry, such as weak cry or strange cry"
                Line(text: "Her cry has changed, such as a weak or strange cry.", sources: [.newborn]),
            ]),
            Group(step: .pediatrician, lines: [
                // "Any symptoms of illness such as coughing, diarrhea or vomiting"
                Line(text: "She has any sign of illness, such as coughing, diarrhea or vomiting.", sources: [.newborn]),
                // "Changes in feeding. Signs are having to wake up for feeds or can't finish feeds."
                Line(text: "Her feeding has changed: she has to be woken for feeds, or can't finish them.", sources: [.newborn]),
                // "Sweating during feedings"; "Sleeping more than normal"
                Line(text: "She sweats during feeds, or sleeps more than normal.", sources: [.newborn]),
                // "Change in color (such as pale, bluish or gray arms and legs)"; "Soft spot on top of head looks swollen"
                Line(text: "Her arms or legs look pale, blue or gray, or the soft spot on top of her head looks swollen.", sources: [.newborn]),
                // "Fever in baby less than 12 weeks old. Caution: do NOT give your baby any fever medicine before being seen." The limit is the Guide's.
                Line(text: "She has a fever under 12 weeks old: a rectal temperature of 100.4°F (38°C) or higher. Don't give her any fever medicine before she's been seen.", sources: [.newborn]),
                lowTemperature,
            ]),
        ]),
    ]
}
