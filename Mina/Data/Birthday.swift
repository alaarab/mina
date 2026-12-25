import CoreData
import Foundation

extension Baby {
    /// 1.1.1 saved a birthday as midnight where it was picked, and so does this version for a
    /// baby born today. In Los Angeles that is still the evening before, and so is Berlin's in
    /// London: she was a day older there, with every visit and the end of "under three
    /// months, any fever is a call" a day early. This saves it as `ChildAge.birthday(picked:)` makes one.
    ///
    /// Only what is midnight exactly on this phone, for then the day it shows is the one that
    /// was picked. Not on a trip, nor in somebody else's log: a family that moved west and set
    /// the birthday right there has another day's midnight in it for whoever is back east.
    func settleBirthday(in context: NSManagedObjectContext, isShared: Bool, isHome: Bool = TimesHere.isHome(), now: Date = .now, calendar: Calendar = .current) throws {
        guard isHome, !isShared, let saved = birthDate, saved == calendar.startOfDay(for: saved) else { return }
        let everywhere = ChildAge.birthday(picked: saved, now: now, calendar: calendar)
        guard everywhere != saved else { return }
        birthDate = everywhere
        try Logbook.commit(context)
    }
}
