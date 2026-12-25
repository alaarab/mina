import Foundation

/// The patterns Ask holds a question against, each compiled once. Searching a
/// string for a pattern compiles it again every time, and with some seventy of
/// them for one question that was a tenth of a second before anything appeared.
enum AskPatterns {
    private static let lock = NSLock()
    private static var compiled: [String: NSRegularExpression] = [:]

    static func matches(_ pattern: String, in text: String) -> Bool {
        guard let expression = expression(pattern) else { return false }
        return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func ranges(_ pattern: String, in text: String) -> [Range<String.Index>] {
        (expression(pattern)?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { Range($0.range, in: text) }
    }

    static func replacing(_ pattern: String, with template: String, in text: String) -> String {
        expression(pattern)?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template) ?? text
    }

    /// Off the main thread while a parent is still typing, so the first
    /// question doesn't wait for it either.
    static func prepare() {
        Task.detached(priority: .utility) {
            for pattern in AskWords.patterns + AskOrdinary.patterns + AskEmergencies.patterns + AskSafety.patterns + AskDevelopment.patterns + FoodAdvice.patterns + AskSleep.patterns + AskMilk.patterns + AskQuestions.patterns + AskLatest.patterns + AskAtHerAge.patterns + AskToddler.patterns { _ = expression(pattern) }
        }
    }

    private static func expression(_ pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let known = compiled[pattern] { return known }
        guard let new = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("not a pattern: \(pattern)")
            return nil
        }
        compiled[pattern] = new
        return new
    }
}
