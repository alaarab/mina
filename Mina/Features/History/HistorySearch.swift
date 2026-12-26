import Foundation

/// What a typed search means. Most entries have no text of their own: a row
/// says "Wet diaper" or "Nursed · left", but the store holds a kind and a side.
/// So each word is looked for in the text and also read as the kinds, diapers
/// and sides it could be naming. An entry has to match every word.
enum HistorySearch {
    struct Term: Equatable {
        let text: String
        let kinds: [EntryKind]
        let diapers: [DiaperKind]
        let sides: [NursingSide]
        /// Any entry with a picture. A note that is only that says "Photo".
        var photo = false
        /// A medicine's names, when this is one of them.
        var medicine: [String] = []

        var isMedicine: Bool { !medicine.isEmpty || kinds.contains(.medicine) }
        func names(_ action: String) -> Bool { HistorySearch.names(text, [action]) }
    }

    static func terms(_ query: String) -> [Term] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        // "Wet & dirty", "by Mom" and "Added to stash" are how rows read; the joining words match nothing.
        // Nor does "children's" beside a medicine: it may have been logged as only "Tylenol".
        let medicine = !Medicines.named(in: query).isEmpty
        let telling = words.filter { !["&", "and", "by", "to", "from", "·"].contains($0) && !(medicine && Medicines.isForWhom($0)) }
        return (telling.isEmpty ? words : telling).map { word in
            Term(text: word,
                 kinds: EntryKind.allCases.filter { names(word, vocabulary[$0] ?? []) },
                 // A diaper that was both is a wet one and a dirty one.
                 diapers: DiaperKind.allCases.filter { ($0 != .dirty && names(word, ["wet", "pee"])) || ($0 != .wet && names(word, ["dirty", "poop"])) },
                 sides: NursingSide.allCases.filter { names(word, [$0.rawValue]) },
                 photo: names(word, ["photo", "picture"]),
                 medicine: Medicines.named(in: word).flatMap(\.names))
        }
    }

    /// A word names something from its first letters on, so results narrow as it's typed; "naps" is "nap".
    private static func names(_ word: String, _ candidates: [String]) -> Bool {
        let singular = word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
        return candidates.contains { $0.hasPrefix(word) || $0.hasPrefix(singular) }
    }

    /// The words on each kind's rows and buttons, and the plain ones a parent would try.
    private static let vocabulary: [EntryKind: [String]] = [
        .bottle: ["bottle", "feeding", "fed"], .nursing: ["nursing", "nursed", "feeding", "fed"], .pumping: ["pumping", "pumped"],
        .stash: ["stash", "milk"], .solid: ["solid", "food"], .diaper: ["diaper"],
        .sleep: ["sleeping", "slept", "asleep", "nap", "time"], .tummyTime: ["tummy", "time"], .bath: ["bath", "time"],
        .growth: ["growth", "weight", "length", "head"], .medicine: ["medicine", "medication"], .temperature: ["temperature", "fever"],
        .vaccine: ["vaccine", "vaccination", "immunization", "shot"], .checkup: ["checkup", "visit"], .note: ["note"], .milestone: ["milestone"],
    ]
}
