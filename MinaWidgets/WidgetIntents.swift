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
        draft.amountML = milliliters ?? 0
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
        await CareTimerActivities.settle()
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
        await CareTimerActivities.settle()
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
        await CareTimerActivities.settle()
        return .result()
    }
}

// MARK: Live Activities

/// On the nursing and sleep timers, on the Lock Screen and in the Dynamic
/// Island. A locked phone asks for Face ID first, which is iOS's own rule for
/// these; the ones in Control Center work without.

struct TimerSwitchSideIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Switch side"
    static var isDiscoverable = false

    @Parameter(title: "Timer")
    var timer: String?
    /// The side to go to, so that a double tap doesn't go back.
    @Parameter(title: "Side")
    var side: String?

    init() {}
    init(timer: UUID, to side: NursingSide?) {
        self.timer = timer.uuidString
        self.side = side?.rawValue
    }

    func perform() async throws -> some IntentResult {
        let side = side.flatMap { NursingSide(rawValue: $0) }
        if let timer = timer.flatMap({ UUID(uuidString: $0) }) {
            await CareTimerActivities.tapped(timer) { TimerTap.switchSide(timer, to: side) }
        }
        return .result()
    }
}

struct TimerEndIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End the timer"
    static var isDiscoverable = false

    @Parameter(title: "Timer")
    var timer: String?

    init() {}
    init(timer: UUID) { self.timer = timer.uuidString }

    func perform() async throws -> some IntentResult {
        if let timer = timer.flatMap({ UUID(uuidString: $0) }) {
            await CareTimerActivities.tapped(timer) { TimerTap.end(timer) }
        }
        await FeedAlerts.settle()
        return .result()
    }
}
