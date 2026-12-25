import Foundation

/// Under the milestone, once it is ticked that she rolls: swaddling stops now. Nothing is saved for it
/// and there is nothing to put away; it goes by the tick and her birthday.
enum SwaddleAdvice {
    /// By then the lists are past rolling, and she is long past being swaddled.
    static let untilMonth = 9.0

    static func line(under milestone: String, isTicked: Bool, birthDate: Date?, on date: Date = .now) -> String? {
        guard isTicked, isRolling(milestone), birthDate.flatMap({ ChildAge.months(birthDate: $0, on: date) }) ?? 0 < untilMonth else { return nil }
        return Guidance.noMoreSwaddling
    }

    /// "Rolls tummy to back, …" in the Guide, "By 6 months: rolls from her tummy to her back." in Learning & play.
    static func isRolling(_ milestone: String) -> Bool {
        milestone.range(of: #"\brolls\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
