import Foundation

/// The rules behind the logging sheets and the editor, kept free of SwiftUI
/// and Core Data so they can be tested on their own.
enum EntryInput {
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
