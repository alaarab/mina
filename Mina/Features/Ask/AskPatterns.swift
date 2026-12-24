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

    /// Off the main thread while a parent is still typing, so the first
    /// question doesn't wait for it either.
    static func prepare() {
        Task.detached(priority: .utility) {
            for pattern in AskEmergencies.patterns + AskSafety.patterns + AskDevelopment.patterns { _ = expression(pattern) }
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
