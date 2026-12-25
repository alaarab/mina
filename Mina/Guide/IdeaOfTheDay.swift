import CoreData
import Foundation

/// Which idea from Learning & play it is today, for the line on Today and for the
/// widget. The widget extension compiles this file, too.

// MARK: Which one

enum DailyIdea {
    /// Today's idea for her age. It goes by the date and her birthday and
    /// nothing kept on a phone, so both parents read the same one. Nil until
    /// she is born, or while nobody has said when that was.
    static func pick(birthDate: Date?, on now: Date, calendar: Calendar = .current) -> String? {
        guard let birthDate, calendar.startOfDay(for: birthDate) <= now else { return nil }
        return turn(among: Development.checklist(birthDate: birthDate, on: now, calendar: calendar).ideas, on: now, calendar: calendar)
    }

    /// About what a small widget on the smallest iPhone holds. An idea is never cut
    /// short: some end with what keeps her safe.
    static let shortLength = 75

    /// The same one where it fits. On the other days one from her list that does,
    /// again by the date.
    static func pickShort(birthDate: Date?, on now: Date, calendar: Calendar = .current) -> String? {
        let idea = pick(birthDate: birthDate, on: now, calendar: calendar)
        guard let idea, idea.count > shortLength else { return idea }
        let short = Development.checklist(birthDate: birthDate, on: now, calendar: calendar).ideas.filter { $0.count <= shortLength }
        return turn(among: short, on: now, calendar: calendar) ?? idea
    }

    private static func turn(among ideas: [String], on now: Date, calendar: Calendar) -> String? {
        guard !ideas.isEmpty else { return nil }
        let local = now.timeIntervalSinceReferenceDate + Double(calendar.timeZone.secondsFromGMT(for: now))
        let day = Int((local / 86_400).rounded(.down)) % ideas.count
        return ideas[day < 0 ? day + ideas.count : day]
    }
}

// MARK: The widget

/// What the idea widget shows from `date` on. Turning the idea off on Today, where
/// it comes by itself, doesn't empty a widget a parent has put there.
struct IdeaCard: Equatable {
    let date: Date
    /// Her name when there is more than one baby on this phone, else nil.
    var name: String?
    var text: String
    /// For the small size.
    var shortText: String
    /// False when `text` says why there is none. A tap then only opens Mina.
    var isIdea = false

    static let noBirthday = "Add her birthday in Mina to get ideas for her age."
    static let notBorn = "Ideas start the day she's born."

    /// Stand-in for the gallery and while the widget loads.
    static let sample = IdeaCard(date: .now, text: Development.checklists[1].ideas[0], shortText: Development.checklists[1].ideas[0], isIdea: true)

    /// Opens Learning & play. No other app can: the scheme isn't registered, and iOS
    /// hands a widget's address to the app the widget belongs to.
    static let url = URL(string: "mina-widget://ideas")

    /// One for now and one for each midnight of the week: nothing else moves it, and
    /// iOS may not ask again for days.
    static func load(logbook: Logbook = .shared, context: NSManagedObjectContext = PersistenceController.shared.container.viewContext,
                     logOpened: Bool = PersistenceController.shared.loadError == nil, now: Date = .now, calendar: Calendar = .current) -> [IdeaCard] {
        context.performAndWait {
            context.refreshAllObjects()
            let knowsWhichBaby = logbook.knowsWhichBaby(in: context, logOpened: logOpened)
            guard let baby = logbook.currentBaby(in: context), knowsWhichBaby else {
                let notice = WidgetTimeline.notice(logOpened: logOpened && knowsWhichBaby)
                return [IdeaCard(date: now, text: notice, shortText: notice)]
            }
            let name = logbook.nameToShow(for: baby, in: context), born = baby.birthDate
            let midnights = (1...6).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
            return ([now] + midnights).map { date in
                guard let idea = DailyIdea.pick(birthDate: born, on: date, calendar: calendar) else {
                    let why = born == nil ? noBirthday : notBorn
                    return IdeaCard(date: date, name: name, text: why, shortText: why)
                }
                return IdeaCard(date: date, name: name, text: idea, shortText: DailyIdea.pickShort(birthDate: born, on: date, calendar: calendar) ?? idea, isIdea: true)
            }
        }
    }
}
