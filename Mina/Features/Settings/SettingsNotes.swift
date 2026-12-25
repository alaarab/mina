import Foundation

/// The small print in Settings: what a row doesn't say itself. How shifts and the backup
/// alarm work is in Shifts, one tap further.
enum SettingsNotes {
    static func notifications(hasAlarm: Bool) -> String {
        (hasAlarm ? "The feed alarm rings through a Focus too, and moves each time a feed is logged. Stopping it logs nothing; Today asks whether she ate. "
                  : "The feed alarm, which rings through silent mode, needs iOS 26. ")
            + "The reminder comes at her predicted next feed, and silent mode or a Focus keeps it quiet."
    }

    static func whoIsOn(hasManyPhones: Bool) -> String {
        hasManyPhones
            ? "One person is on at a time. Their phone rings the feed alarm and is told what the others log. With nobody on, every phone does both."
            : "For two phones with the same log. The one that's on rings the feed alarm and is told what the other logs. With nobody on, both do."
    }

    /// In Shifts.
    static func shifts(hasManyPhones: Bool) -> String {
        hasManyPhones
            ? "Take over with “I'm on” on Today, or set a schedule here. It is the same every day: a sitter who comes on some evenings taps “I'm on” then, and “Hand off” on leaving. \(trip)\n\nIf a feed is 30 minutes overdue and nothing is logged, other phones may ring too: a backup alarm, in case the first one wasn't heard. If one shouldn't, turn its feed alarm and reminder off. A phone backs up only feeds it logged, or that were during its own shift, came due shortly before it, or were while nobody was on, and can't tell when another is off or its battery is empty. Charge the one that's on."
            : "Take over with “I'm on”, which Today shows once there is a second phone, or set a nightly schedule here. \(trip)\n\nIf a feed is 30 minutes overdue and nothing is logged, the other phone may ring too: a backup alarm, in case the first one wasn't heard. If it shouldn't, turn its feed alarm and reminder off. It backs up only feeds it logged, or that were during its own shift or came due shortly before it, and can't tell when your phone is off or its battery is empty. Charge the one that's on."
    }

    /// Under the shifts themselves. `first` is what is only there after a share has ended or on a trip.
    static func schedule(name: String, hasOthers: Bool, hasManyPhones: Bool, first: [String?]) -> String {
        let phones = hasManyPhones ? "every phone" : "both phones"
        let whose = hasOthers ? "These are \(name)'s shifts, on \(phones). Each baby has her own, so set them up there as well. " : ""
        let always = "\(whose)A shift can cross midnight. Tap the phone icon on your own shift so it follows your phone even if you change your name. Anything outside a shift goes to \(phones)."
        return (first.compactMap { $0 } + [always]).joined(separator: "\n\n")
    }

    private static let trip = "The schedule goes by the clock where she is: that of the phone that last logged a feed, a diaper or a sleep."

    static let quiet = "This phone then gets no feed alarm, no reminder and no alert. Every phone has quiet hours of its own."

    static func display(hours: String, hasOthers: Bool) -> String {
        "Dim mode uses Mina's dark colors from \(hours); the screen's brightness stays as it is.\n\n"
            + "A timer shows \(hasOthers ? "for the selected baby, " : "")on the phone it was started on, for up to 8 hours, with buttons to switch sides and to end it."
    }

    static func siri(example: String, hasControls: Bool) -> String {
        "“Hey Siri, my baby ate \(example).” No setup needed." + (hasControls ? " How to add Mina's buttons to Control Center is in there too." : "")
    }

    /// `isShared` is whether somebody shared it with this phone, which then keeps no backups of it.
    static func backups(hasOthers: Bool, isShared: Bool = false) -> String {
        (isShared ? "This log's automatic backups are on the phone of the parent who shared it."
            : "Deleted something by mistake? The automatic backups can put it back. They are only on this phone, so export the log to a file now and then and keep that somewhere else.")
            + (hasOthers ? " A file holds one baby's log. For another, pick her under “Showing” at the top." : "")
            + "\n\nImporting adds only entries that aren't in the log yet, so the same file twice is safe."
    }
}
