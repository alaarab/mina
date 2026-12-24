import AppIntents
import CoreData
import WidgetKit

/// Buttons on the widgets and Control Center. They conform to
/// `LiveActivityIntent`, which makes the system perform them in the app's
/// process (launched in the background if needed) rather than the widget's:
/// that is where the feed alarm is re-armed and where CloudKit exports at
/// once. Run in the widget's process instead, a bottle logged from the widget
/// left the alarm armed for the previous feed and it rang anyway.
/// Hidden from Shortcuts, where the app's own intents already cover this.
struct WidgetLogBottleIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log last bottle amount"
    static var isDiscoverable = false

    /// What the button showed: a widget can be behind on both. The baby is nil
    /// while there is one, and both are on a button drawn by an earlier build.
    @Parameter(title: "Baby")
    var baby: String?
    @Parameter(title: "Milliliters")
    var milliliters: Double?

    init() {}
    init(baby: String?, milliliters: Double) {
        self.baby = baby
        self.milliliters = milliliters
    }

    func perform() async throws -> some IntentResult {
        var draft = EntryDraft(kind: .bottle)
        draft.amountML = milliliters ?? Prefs.lastBottleML
        logFromWidget(draft, baby: baby)
        await FeedAlerts.settle()
        return .result()
    }
}

struct WidgetLogPeeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log a pee"
    static var isDiscoverable = false

    @Parameter(title: "Baby")
    var baby: String?

    init() {}
    init(baby: String?) { self.baby = baby }

    func perform() async throws -> some IntentResult {
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = .wet
        logFromWidget(draft, baby: baby)
        return .result()
    }
}

struct WidgetLogPoopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log a poop"
    static var isDiscoverable = false

    @Parameter(title: "Baby")
    var baby: String?

    init() {}
    init(baby: String?) { self.baby = baby }

    func perform() async throws -> some IntentResult {
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = .dirty
        logFromWidget(draft, baby: baby)
        return .result()
    }
}

struct WidgetToggleSleepIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start or end sleep"
    static var isDiscoverable = false

    /// What the button said: true for "Sleep", false for "Awake". Nil only on a
    /// widget last drawn by a build whose button flipped whatever was saved.
    @Parameter(title: "Asleep")
    var asleep: Bool?
    @Parameter(title: "Baby")
    var baby: String?

    init() {}
    init(asleep: Bool, baby: String?) {
        self.asleep = asleep
        self.baby = baby
    }

    func perform() async throws -> some IntentResult {
        setSleepFromWidget(asleep, baby: baby)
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
    @Parameter(title: "Baby")
    var baby: String?

    init() {}
    init(baby: String?) { self.baby = baby }

    func perform() async throws -> some IntentResult {
        setSleepFromWidget(value, baby: baby)
        return .result()
    }
}

struct WidgetSetNursingIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Start or stop nursing"
    static var isDiscoverable = false

    @Parameter(title: "Nursing")
    var value: Bool
    @Parameter(title: "Baby")
    var baby: String?

    init() {}
    init(baby: String?) { self.baby = baby }

    func perform() async throws -> some IntentResult {
        let context = PersistenceController.shared.container.viewContext
        context.performAndWait {
            WidgetTap.save {
                let baby = try Logbook.shared.babyForTap(on: self.baby, in: context)
                if value {
                    try Logbook.shared.startNursing(side: Prefs.suggestedNursingSide, for: baby, in: context)
                } else if let running = Logbook.shared.ongoingNursing(for: baby, in: context) {
                    try Logbook.shared.endNursing(running, in: context)
                }
            }
        }
        await FeedAlerts.settle()
        return .result()
    }
}
