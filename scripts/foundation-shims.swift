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

@MainActor final class WatchBridge { static let shared = WatchBridge() }

enum EntryIndex { static func refresh() {} }
enum PhotoStore { static func prepare(data: Data) -> EntryPhoto? { fatalError("photos need the simulator") } }

// MARK: WidgetKit and App Intents

enum LogNursingIntent {}
enum UndoLastEntryIntent {}

final class WidgetCenter { static let shared = WidgetCenter(); func reloadAllTimelines() {} }
final class ControlCenter { static let shared = ControlCenter(); func reloadAllControls() {} }

struct LocalizedStringResource: ExpressibleByStringLiteral { init(stringLiteral: String) {} }
protocol CustomLocalizedStringResourceConvertible { var localizedStringResource: LocalizedStringResource { get } }

// MARK: Alerts, which never fire from here

enum FeedAlerts { static func refresh(settingsChanged: Bool = false) {} }
enum FeedAlarm {}
enum PartnerAlerts {}
enum NanitSync {}
