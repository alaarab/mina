import Foundation

/// What a question says before something goes that no Undo brings back.
enum BeforeTheTap {
    /// In the editor. Swiped away or held in a list, an entry has an Undo bar; from here
    /// it has none, and today's is in no automatic backup yet.
    static func deleteEntry(hasPhoto: Bool) -> String {
        "\(hasPhoto ? "It goes, with its photo," : "It goes") from every phone that has this log. There is no undo."
    }

    static let clearSchedule = "Everybody's shifts go, on every phone that has this log. Then nobody is on, and a feed alarm rings on each phone that has it turned on."
}
