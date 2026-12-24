import Foundation

/// The rules behind the logging sheets and the editor, kept free of SwiftUI
/// and Core Data so they can be tested on their own.
enum EntryInput {
    // MARK: Numbers

    /// Reads what the decimal pad types in any region: "4.5", "4,5", "٤٫٥".
    /// Nil when it isn't one plain number, zero for a lone separator on the
    /// way to ".5".
    static func number(_ text: String) -> Double? {
        var plain = ""
        for character in text.trimmingCharacters(in: .whitespaces) {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                plain += String(digit)
            } else if ".,٫".contains(character), !plain.contains(".") {
                plain += "."
            } else {
                return nil
            }
        }
        return plain == "." ? 0 : Double(plain)
    }

    /// How a number field shows a value; zero is left to the placeholder.
    static func text(_ value: Double) -> String { value == 0 ? "" : VolumeUnit.trim(value) }

    /// One keystroke in a number field: what it should show, and the value it
    /// now stands for. An emptied field is zero, not the number that was there
    /// before; a keystroke that makes no number is taken back.
    static func typed(_ text: String, replacing old: String, maximum: Double) -> (text: String, value: Double) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return ("", 0) }
        guard let value = number(text) else {
            return number(old).map { (old, min($0, maximum)) } ?? ("", 0)
        }
        return value > maximum ? (VolumeUnit.trim(maximum), maximum) : (text, value)
    }

    // MARK: Times

    /// When a session of this length started, given that it is already over.
    /// No chosen start means "she just finished", so it counts back from now.
    static func finishedStart(_ chosen: Date?, length: TimeInterval, now: Date) -> Date {
        let latest = now.addingTimeInterval(-length)
        return min(chosen ?? latest, latest)
    }

    /// A running nursing timer's side log ("left:1000|right:1600") after its
    /// start, or the side it started on, was corrected. The first stamp has to
    /// follow the start, or the split at the end wouldn't add up.
    static func sideLog(_ log: String, start: Date, side: String?) -> String {
        var segments = log.split(separator: "|").map(String.init)
        guard let first = segments.first?.split(separator: ":").first else { return log }
        segments[0] = "\(side ?? String(first)):\(Int(start.timeIntervalSince1970))"
        return segments.joined(separator: "|")
    }
}
