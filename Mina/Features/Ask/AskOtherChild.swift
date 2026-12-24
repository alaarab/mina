import Foundation

/// Ask reads one log, the one on screen. "How much did Olivia eat?" over Mina's
/// got Mina's numbers, and "Olivia has a fever" the lines for Mina's age: a
/// toddler's, if Olivia is the newborn. So a question that names another child
/// is looked up in the Guide at that child's age, and never answered from this log.
enum AskOtherChild {
    static func named(in question: String, among babies: [Baby], shown: Baby) -> Baby? {
        let asked = plain(question), own = plain(shown.displayName)
        return babies.first { baby in
            let name = plain(baby.displayName)
            // One baby can have two logs, and one without a name is called "Baby".
            guard baby != shown, name.lowercased() != own.lowercased(), name != "Baby" else { return false }
            let first = String(name.prefix { $0 != " " }), isShared = first.lowercased() == own.prefix { $0 != " " }.lowercased()
            return mentions(name, in: asked) || !isShared && mentions(first, in: asked)
        }
    }

    static func reply(about other: Baby, over shown: Baby) -> String {
        "This is \(shown.displayName)'s log, so Ask can't answer about \(other.displayName) from it. Pick \(other.displayName) under “Showing” at the top of Settings, then ask again."
    }

    private static func plain(_ text: String) -> String { text.folding(options: .diacriticInsensitive, locale: nil) }

    private static func mentions(_ name: String, in asked: String) -> Bool {
        let word = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#
        guard name.count < 3 || everyday.contains(name.lowercased()) else { return AskPatterns.matches(word, in: asked) }
        // "Will she sleep?" isn't about Will. "Did Will sleep?" and "Will slept badly" are.
        return AskPatterns.matches("(?-i:\(word))" + #"(?! (she|he|her|his|i|we|you|it|they|the|this|that|my|our|there|baby)\b)"#, in: asked)
    }

    /// Names that are also words a question can hold.
    private static let everyday: Set<String> = [
        "will", "may", "hope", "grace", "joy", "faith", "rose", "mark", "bill", "pat", "sue", "art", "drew", "grant", "chase", "hunter", "summer", "june",
        "april", "august", "dawn", "autumn", "ray", "dot", "sky", "star", "angel", "honey", "max", "lane", "reed", "wade", "rich", "jack", "miles", "king", "ace", "melody",
    ]
}
