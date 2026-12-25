import AppIntents
import CoreData
import Foundation
import WidgetKit

/// Buttons on the widgets and Control Center. They conform to
/// `LiveActivityIntent`, which makes the system perform them in the app's
/// process (launched in the background if needed) rather than the widget's:
/// that is where the feed alarm is re-armed and where CloudKit exports at
/// once. Run in the widget's process instead, a bottle logged from the widget
/// left the alarm armed for the previous feed and it rang anyway.
/// Hidden from Shortcuts, where the app's own intents already cover this.
///
/// A widget can be minutes old, so each button carries the baby, the amount
/// and the sleep it was showing. Buttons drawn before an update carry none of
/// these and act on the current log.
enum WidgetAction {
    case bottle(Double)
    case diaper(DiaperKind)
    case sleep(asleep: Bool?, entryID: UUID?)

    func apply(babyID: String?, log: Logbook, in context: NSManagedObjectContext) throws {
        guard let baby = try Self.baby(babyID, log: log, in: context) else { return }
        switch self {
        case .bottle(let amount):
            var draft = EntryDraft(kind: .bottle)
            draft.amountML = amount
            try log.add(draft, to: baby, in: context)
        case .diaper(let kind):
            var draft = EntryDraft(kind: .diaper)
            draft.diaper = kind
            try log.add(draft, to: baby, in: context)
        case .sleep(let asleep, let entryID):
            if let asleep {
                try log.setSleep(asleep: asleep, observedID: entryID, for: baby, in: context)
            } else if try log.endSleep(for: baby, in: context) == nil {
                try log.add(EntryDraft(kind: .sleep), to: baby, in: context)
            }
        }
    }

    private static func baby(_ id: String?, log: Logbook, in context: NSManagedObjectContext) throws -> Baby? {
        if let error = log.persistence.loadError { throw error }
        guard let id else { return log.currentBaby(in: context) }
        return try context.fetch(Baby.request()).first { $0.id?.uuidString == id }
    }

    func perform(babyID: String?) throws {
        let context = PersistenceController.shared.container.viewContext
        // Redraw even when nothing was logged: the button was out of date.
        defer { Logbook.widgetsChanged() }
        try context.performAndWait { try apply(babyID: babyID, log: .shared, in: context) }
    }
}

struct WidgetLogBottleIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log last bottle amount"
    static var isDiscoverable = false
    @Parameter(title: "Baby") var babyID: String?
    @Parameter(title: "Milliliters") var amountML: Double?

    init() {}
    init(babyID: UUID?, amountML: Double) {
        self.babyID = babyID?.uuidString
        self.amountML = amountML
    }

    var action: WidgetAction { .bottle(amountML ?? Prefs.lastBottleML) }

    func perform() async throws -> some IntentResult {
        try action.perform(babyID: babyID)
        return .result()
    }
}

struct WidgetLogPeeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log a pee"
    static var isDiscoverable = false
    @Parameter(title: "Baby") var babyID: String?

    init() {}
    init(babyID: UUID?) { self.babyID = babyID?.uuidString }

    func perform() async throws -> some IntentResult {
        try WidgetAction.diaper(.wet).perform(babyID: babyID)
        return .result()
    }
}

struct WidgetLogPoopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log a poop"
    static var isDiscoverable = false
    @Parameter(title: "Baby") var babyID: String?

    init() {}
    init(babyID: UUID?) { self.babyID = babyID?.uuidString }

    func perform() async throws -> some IntentResult {
        try WidgetAction.diaper(.dirty).perform(babyID: babyID)
        return .result()
    }
}

struct WidgetToggleSleepIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start or end sleep"
    static var isDiscoverable = false
    @Parameter(title: "Baby") var babyID: String?
    @Parameter(title: "Asleep") var asleep: Bool?
    @Parameter(title: "Sleep entry") var entryID: String?

    init() {}
    init(babyID: UUID?, asleep: Bool, entryID: UUID?) {
        self.babyID = babyID?.uuidString
        self.asleep = asleep
        self.entryID = entryID?.uuidString
    }

    func perform() async throws -> some IntentResult {
        try WidgetAction.sleep(asleep: asleep, entryID: entryID.flatMap(UUID.init(uuidString:))).perform(babyID: babyID)
        return .result()
    }
}

// MARK: Control Center

/// The Control Center toggles set a state rather than flip one: the system
/// fills in `value` with the side of the switch the parent just tapped, so a
/// stale control can't end a sleep that was meant to start.

struct WidgetSetSleepIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Start or end sleep"
    static var isDiscoverable = false

    @Parameter(title: "Asleep")
    var value: Bool

    func perform() async throws -> some IntentResult {
        let context = PersistenceController.shared.container.viewContext
        context.performAndWait {
            guard let baby = Logbook.shared.currentBaby(in: context) else { return }
            if value {
                guard Logbook.shared.ongoingSleep(for: baby, in: context) == nil else { return }
                _ = try? Logbook.shared.add(EntryDraft(kind: .sleep), to: baby, in: context)
            } else {
                _ = try? Logbook.shared.endSleep(for: baby, in: context)
            }
        }
        return .result()
    }
}

struct WidgetSetNursingIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Start or stop nursing"
    static var isDiscoverable = false

    @Parameter(title: "Nursing")
    var value: Bool

    func perform() async throws -> some IntentResult {
        let context = PersistenceController.shared.container.viewContext
        context.performAndWait {
            guard let baby = Logbook.shared.currentBaby(in: context) else { return }
            if value {
                _ = try? Logbook.shared.startNursing(side: Prefs.suggestedNursingSide, for: baby, in: context)
            } else if let running = Logbook.shared.ongoingNursing(for: baby, in: context) {
                _ = try? Logbook.shared.endNursing(running, in: context)
            }
        }
        return .result()
    }
}
