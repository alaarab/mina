// Compiled only by scripts/test-age-core.py, in place of the Apple frameworks
// that Mina's log touches in passing (a row's colour, a widget to reload). Just
// enough for the real sources to type-check: nothing here schedules or draws, so
// a test that needs that belongs in the simulator run. Storing and fetching are
// in coredata-standin.swift.
import Foundation

// MARK: SwiftUI

struct Color: Equatable {}

enum MinaTheme {
    static let accent = Color(), bottle = Color(), nursing = Color(), diaper = Color(), diaperDirty = Color()
    static let sleep = Color(), note = Color(), warning = Color(), danger = Color()
}

protocol DynamicProperty {}

#if !canImport(ObjectiveC)
func autoreleasepool<Result>(invoking body: () throws -> Result) rethrows -> Result { try body() }
#endif

@propertyWrapper
struct AppStorage<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) { self.wrappedValue = wrappedValue }
}

// MARK: The app's own, as far as the log's code calls it

/// Its setup is all store files and CloudKit; the script adds the methods that aren't.
final class PersistenceController {
    static let shared = PersistenceController(inMemory: true)
    static let isExtension = false
    let container = NSPersistentCloudKitContainer()
    let loadError: Error? = nil
    let sharedStore: NSPersistentStore? = nil
    var privateStore: NSPersistentStore? { container.persistentStoreCoordinator.persistentStores.first }
    init(inMemory: Bool) {}
    func newBackgroundContext() -> NSManagedObjectContext { container.newBackgroundContext() }
    func isViewOnly(_ baby: Baby) -> Bool { false }
}

enum EntryIndex { static func refresh() {} }
enum PhotoStore { static func prepare(data: Data) -> EntryPhoto? { fatalError("photos need the simulator") } }

// MARK: WidgetKit and App Intents

enum EndSleepIntent {}
enum LogNursingIntent {}
enum UndoLastEntryIntent {}

final class WidgetCenter { static let shared = WidgetCenter(); func reloadAllTimelines() {} }
final class ControlCenter { static let shared = ControlCenter(); func reloadAllControls() {} }

struct LocalizedStringResource: ExpressibleByStringInterpolation { init(stringLiteral: String) {} }
protocol CustomLocalizedStringResourceConvertible { var localizedStringResource: LocalizedStringResource { get } }

protocol AppEnum: CaseIterable, Hashable {}
protocol AppEntity {}
protocol EntityQuery {}
struct TypeDisplayRepresentation: ExpressibleByStringLiteral {
    init(name: LocalizedStringResource) {}
    init(stringLiteral: String) {}
}
struct DisplayRepresentation: ExpressibleByStringLiteral {
    init(title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil, synonyms: [LocalizedStringResource] = []) {}
    init(stringLiteral: String) {}
}
@propertyWrapper
struct Property<Value> {
    private var value: Value?
    var wrappedValue: Value { get { value! } set { value = newValue } }
    init(title: LocalizedStringResource) {}
}

// MARK: The watch, never paired from here

enum WCSessionActivationState { case activated, inactive, notActivated }
protocol WCSessionDelegate: AnyObject {}
final class WCSession {
    static let `default` = WCSession()
    static func isSupported() -> Bool { false }
    weak var delegate: WCSessionDelegate?
    let activationState = WCSessionActivationState.notActivated
    let isPaired = false, isWatchAppInstalled = false
    func activate() {}
    func updateApplicationContext(_ payload: [String: Any]) throws {}
}
enum UIApplication { static let didBecomeActiveNotification = Notification.Name("didBecomeActive") }

// MARK: Alerts, which never fire from here

struct UNNotificationSound { static let `default` = UNNotificationSound() }
final class UNMutableNotificationContent { var title = "", body = "", threadIdentifier = ""; var sound: UNNotificationSound? }
class UNNotificationTrigger {}
final class UNTimeIntervalNotificationTrigger: UNNotificationTrigger {
    let timeInterval: TimeInterval
    init(timeInterval: TimeInterval, repeats: Bool) { self.timeInterval = timeInterval }
}
struct UNNotificationRequest { let identifier: String; let content: UNMutableNotificationContent; let trigger: UNNotificationTrigger? }
final class UNUserNotificationCenter {
    static func current() -> UNUserNotificationCenter { UNUserNotificationCenter() }
    func removePendingNotificationRequests(withIdentifiers: [String]) {}
    func add(_ request: UNNotificationRequest) {}
}

enum FeedAlerts {
    static func refresh(settingsChanged: Bool = false) {}
    static func settle() async {}
}
enum FeedAlarm {}
enum PartnerAlerts {}
enum NanitSync {}
