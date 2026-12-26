import Foundation

/// The same medicine under another name. One parent logs "Tylenol", the other
/// looks for "acetaminophen", reads that there is nothing, and gives a second
/// dose. So whatever looks for a medicine by name looks for its other names too.
/// What was logged is shown as it was typed.
///
/// Each row is what the American Academy of Pediatrics says on the page above
/// it. Add a name only with such a page open. "Such as" means that there are
/// more brands than these, and a cold medicine with acetaminophen in it has a
/// name of its own that isn't here. So nothing on screen may say that Mina knows
/// every name, or that an empty search means none was given. How much and how
/// often is for the bottle and her pediatrician.
/// Pages read December 24, 2026.
enum Medicines {
    struct Medicine: Equatable {
        let names: [String]
    }

    static let all = [
        // healthychildren.org, "Acetaminophen Dosing Tables for Fever and Pain in Children", last updated 1/30/2026:
        // "Acetaminophen (also called paracetamol) is a medicine used to reduce fever and pain. It is sold as a generic
        // or store brand and under brand names such as Tylenol®, Feverall®, Tempra®, Actamin®, and Panadol®."
        Medicine(names: ["acetaminophen", "paracetamol", "Tylenol", "Feverall", "Tempra", "Actamin", "Panadol"]),
        // healthychildren.org, "Ibuprofen Dosing Table for Fever and Pain", last updated 9/19/2024:
        // "Ibuprofen (also known as Motrin and Advil) is a medicine used to reduce fever and pain."
        Medicine(names: ["ibuprofen", "Motrin", "Advil"]),
    ]

    /// The medicines named in `text`, by whole words: "temp" is on its way to
    /// "temperature", not to Tempra.
    static func named(in text: String) -> [Medicine] {
        let words = Set(words(in: text))
        return all.filter { $0.names.contains { words.contains($0.lowercased()) } }
    }

    /// Who it's for, in front of the name: "Children's Tylenol", "infant Tylenol".
    static func isForWhom(_ word: String) -> Bool { forWhom.contains(words(in: word).joined()) }
    private static let forWhom: Set = ["infant", "infants", "child", "childs", "children", "childrens", "kid", "kids", "baby", "babys", "babies", "junior"]

    /// Whether an entry is about the medicine called `name`, whatever else it says:
    /// "Gave Tylenol for teething" is a dose of acetaminophen.
    static func isAbout(_ name: String, in label: String) -> Bool {
        let wanted = named(in: name), words = words(in: MedicineName.name(in: name)).filter { !forWhom.contains($0) }
        return named(in: label).contains(where: wanted.contains) || (!words.isEmpty && Set(words).isSubset(of: self.words(in: label)))
    }

    /// Whether two entries can be one dose: the same medicine under any of its
    /// names and nothing beside it, for "Tylenol Cold" is something else. Nil without a name.
    static func key(of label: String) -> String? {
        let name = words(in: MedicineName.name(in: label)).filter { !forWhom.contains($0) }
        guard !name.isEmpty else { return nil }
        if name.count == 1, let known = named(in: name[0]).first { return known.names[0] }
        return name.joined(separator: " ")
    }

    /// Whether a label is a vitamin by its name and nothing else: "Vitamin D3 · 400 IU".
    ///
    /// It is given every day and logged twice all the time, and whom to call about
    /// too much of a medicine, shown over that, is soon not read any more. The line
    /// is drawn at what the words say, so one word more and it counts as a medicine:
    /// "Vitamin D and Tylenol", "Vitamin D with iron", and "Multivitamin", which may
    /// have iron in it without saying so. So does any name Mina doesn't know.
    static func isPlainlyAVitamin(_ label: String) -> Bool {
        let words = words(in: label)
        return words.contains { ["vitamin", "vitamins", "vit", "d3"].contains($0) } && words.allSatisfy { word in
            forWhom.contains(word) || ["vitamin", "vitamins", "vit"].contains(word)
                || word.range(of: #"^([abcdek]\d{0,2}|\d*(iu|mcg|ug|µg|μg|mg|ml|drops?|units?)?)$"#, options: .regularExpression) != nil
        }
    }

    /// Lowercased, with "Infants’" and "Infant's" as one word, and "Tylenol®," as Tylenol.
    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { !"'’‘®™".contains($0) }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
