import Foundation

/// When to call, and whom. Each line is what the American Academy of Pediatrics
/// says on the page it names, in plainer words; the sentence it comes from is above it.
/// Change one only with that page open. There is no first aid or dose here, and nothing says to wait.
/// Pages read December 24, 2026.
enum Emergencies {
    struct Line: Equatable {
        let text: String
        let sources: [Source]
    }

    struct Topic: Identifiable {
        let id: String
        let title: String
        let lines: [Line]
        var callsPoisonControl = false

        var calls: [Call] { callsPoisonControl ? [.emergency, .poisonControl] : [.emergency] }
        var numbers: String { callsPoisonControl ? Emergencies.numbers : Emergencies.emergencyNumber }
    }

    /// A number to tap. The phone asks before it dials.
    struct Call: Equatable {
        let title: String
        let url: String

        static let emergency = Call(title: "Call 911", url: "tel:911")
        static let poisonControl = Call(title: "Call Poison Control: 1-800-222-1222", url: "tel:18002221222")
    }

    enum Source: CaseIterable {
        case ems, needs911, newborn, head, poison, medicineSafety, medicineAmount, harmless, object, waterBeads, burn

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
            }
        }

        var url: String {
            let site = "https://www.healthychildren.org/English/", checker = site + "tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom="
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
            }
        }
    }

    // MARK: Whom to call

    // "If you're not sure what's wrong, but you believe your child is in danger, call 911. The operator
    // will ask questions and guide you through the next steps in finding the care your child may need."
    // "Always be prepared to tell the EMS dispatcher your exact location."
    static let ifInDanger = "If you think she's in danger, call 911, even if you're not sure what's wrong. The operator will ask questions and guide you. Be ready to say exactly where you are."

    // "call 911 or your local emergency number immediately"
    static let emergencyNumber = "911, or your local emergency number."
    static let numbers = emergencyNumber + " Poison Control is a US number."

    static let calls = [Call.emergency, .poisonControl]

    // MARK: What happened

    static let topics: [Topic] = [
        Topic(id: "breathing", title: "Trouble breathing, or blue or gray lips", lines: [
            // "Call emergency medical services immediately for any of the following: … Difficulty breathing"; "call 911 immediately if your child or teen: Can't breathe"
            Line(text: "Call 911 if she can't breathe or has trouble breathing.", sources: [.ems, .needs911]),
            // "Skin or lips that look blue, purple or gray"
            Line(text: "Call 911 if her skin or lips look blue, purple or gray.", sources: [.ems]),
            // "Chokes on something you can't get loose"
            Line(text: "Call 911 if she's choking on something you can't get loose.", sources: [.needs911]),
        ]),
        Topic(id: "seizure", title: "A seizure", lines: [
            // "Has a seizure"
            Line(text: "Call 911 if she has a seizure.", sources: [.needs911]),
            // "Rhythmic jerking of arms and legs and a loss of responsiveness (seizure)"
            Line(text: "It can look like her arms and legs jerking in a rhythm while she doesn't respond.", sources: [.ems]),
            // "If your child is having a seizure, … Do not put anything in their mouth."
            Line(text: "Don't put anything in her mouth.", sources: [.needs911]),
        ]),
        Topic(id: "unresponsive", title: "Not waking up, or not responding", lines: [
            // "Unresponsive, unconscious"; "Can't wake up"
            Line(text: "Call 911 if she's unconscious, doesn't respond or can't be woken.", sources: [.ems, .newborn]),
            // "Decreased alertness"; "Decreasing responsiveness"
            Line(text: "Call 911 if she's less alert than usual, or responds less and less.", sources: [.ems]),
            // "Call 911 Now … Not moving or very weak"
            Line(text: "In her first month, also call 911 if she isn't moving or is very weak.", sources: [.newborn]),
        ]),
        Topic(id: "head", title: "A fall or a hit to the head", lines: [
            // "Loses consciousness"; "Has a seizure"; "Hard to wake up"; "Head injury and/or: decrease in level of alertness; confusion; …"
            Line(text: "After a hit to the head, call 911 if she passes out, has a seizure, is hard to wake or less alert, or seems confused.", sources: [.needs911, .head, .ems]),
            // "… headache; vomiting; irritability; difficulty walking"; "Not moving neck normally"; "Walking not steady or weakness of arms/legs present now"
            Line(text: "Also call 911 if she's vomiting or irritable, has a headache, has a weak arm or leg, or can't walk or move her neck as usual.", sources: [.ems, .head]),
            // "Call Doctor or Seek Care Now: Age less than 1 year old"
            Line(text: "Under 1 year: call her pediatrician or get care now after any head injury.", sources: [.head]),
            // "Large swelling (larger than 1 inch or 2.5 cm)"; "Large dent in skull"; "Blow from hard object"; "Fall from a dangerous height"
            Line(text: "At any age, call or get care now after a fall from a dangerous height or a blow from something hard, or if she has a large dent in her skull or a swelling larger than 1 inch (2.5 cm).", sources: [.head]),
        ]),
        Topic(id: "battery", title: "A button battery", lines: [
            // "If your child has swallowed a button-cell battery or a battery is lodged in their nose, ear, or throat, seek treatment in a hospital
            // emergency department immediately."; "Button battery (saw or suspect child swallowed)"
            Line(text: "If she swallowed a button battery, or you think she did, take her to a hospital emergency department now.", sources: [.poison, .object]),
            Line(text: "Go now too if a battery is stuck in her nose, ear or throat.", sources: [.poison]),
            // "Serious tissue damage can occur in as little as 2 hours."
            Line(text: "It can do serious damage in as little as 2 hours.", sources: [.poison]),
        ]),
        Topic(id: "swallowed", title: "A magnet or another object she swallowed", lines: [
            // "Call 911 Now: Trouble breathing"
            Line(text: "Call 911 if she has trouble breathing.", sources: [.object]),
            // "Go to ER Now … Magnet (saw or suspect child swallowed it)"; "Sharp or pointed object"
            Line(text: "Go to an emergency department now for a magnet, even if you only suspect it, or for anything sharp.", sources: [.object]),
            // "Symptoms of blocked esophagus. These include: can't swallow like normal, drooling, spitting, gagging, or vomiting."
            Line(text: "Go now too if she can't swallow as usual, or is drooling, spitting, gagging or vomiting.", sources: [.object]),
            // "If you suspect your child swallowed water beads or put them into their ears, seek treatment right away."
            Line(text: "Get her treated right away if you suspect she swallowed a water bead or put one in her ear.", sources: [.waterBeads]),
            // "Call Doctor or Seek Care Now … Age less than 2 years old"
            Line(text: "Any other object, under 2 years: call her pediatrician or get care now.", sources: [.object]),
            // "Object is 1 or more inches (25 mm) across and no symptoms"; "Coins … Call your child's doctor to be sure."
            Line(text: "From 2 years: do the same if it's 1 inch (2.5 cm) or more across. Call about a coin too, to be sure.", sources: [.object]),
        ]),
        Topic(id: "poison", title: "Medicine, cleaning products or other poisons", lines: [
            // "If your child is unconscious, not breathing, having seizures or other worrisome symptoms from possible poison contact or ingestion, call 911"
            Line(text: "Call 911 if she's unconscious, not breathing, having a seizure or has other worrying symptoms.", sources: [.medicineSafety, .poison]),
            // "If your child swallows something that could be toxic, call 1-800-222-1222 for immediate help, even if they show no signs or symptoms of sickness."
            Line(text: "If she swallowed something that could be poisonous, such as a medicine or a cleaning product, call Poison Control now, even if she shows no signs of it: 1-800-222-1222.", sources: [.needs911]),
            // "Your child swallowed something and you are not sure it is harmless."; "If you think your child has taken too much of this or any
            // medicine, call poison control"; "Medicines meant for someone else"
            Line(text: "Call them too if you're not sure it's harmless, or if you think she had too much of any medicine or one meant for someone else.", sources: [.harmless, .medicineAmount, .needs911]),
            // "Do not make your child vomit. Do not use syrup of ipecac."
            Line(text: "Don't make her vomit. Don't give her syrup of ipecac.", sources: [.poison]),
            // "Have the package of what your child swallowed in hand when you call."
            Line(text: "Have the package in your hand when you call.", sources: [.needs911]),
        ], callsPoisonControl: true),
        Topic(id: "burn", title: "A burn", lines: [
            // "Deep and/or large cut or burn"; "Hard to wake up"; "Acts or talks confused"
            Line(text: "Call 911 if the burn is deep or large, or if she's hard to wake or seems confused.", sources: [.ems, .burn]),
            // "Trouble breathing with burn to the face"; "Trouble breathing after being near fire, smoke or fumes"
            Line(text: "Call 911 if she has trouble breathing after a burn to her face, or after being near fire, smoke or fumes.", sources: [.burn]),
            // "Call Doctor or Seek Care Now: Eye or eyelid burn"; "Burn goes all the way around an arm or leg"; "Center of the burn is white or charred"; "Electrical burn"; "Chemical burn"
            Line(text: "Call her pediatrician or get care now if the burn is on her eye or eyelid, goes all the way around an arm or leg, is white or charred in the middle, or came from electricity or a chemical.", sources: [.burn]),
            // "You think your child has a serious burn"
            Line(text: "Do that for any burn you think is serious.", sources: [.burn]),
        ]),
    ]
}
