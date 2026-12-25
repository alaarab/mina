// Compiled only by scripts/test-age-core.py, in place of the Apple frameworks
// that Mina's logic touches in passing (a notification to schedule, a widget to
// reload). Just enough for the real sources to type-check: nothing here draws,
// rings or reaches a network, so a test that needs that belongs in the simulator
// run. Storing and fetching are in coredata-standin.swift.
//
// Whatever in the app needs more than this is left out by itself. Add to this
// file only when a test needs that code, which the script then says.
import Foundation

// MARK: The app's own

// Where the app has a type of the same name, what is written here replaces it
// member by member, and the rest of the type still comes from the app.

/// Its setup is all store files and CloudKit.
final class PersistenceController {
    static let shared = PersistenceController(inMemory: true)
    static let isExtension = false
    let container = NSPersistentCloudKitContainer()
    // As in the app, or a test that sets one passes here and doesn't compile in Xcode.
    private(set) var loadError: Error?
    private(set) var sharedStore: NSPersistentStore?
    var privateStore: NSPersistentStore? { container.persistentStoreCoordinator.persistentStores.first }
    let inMemory = true, cloud = false
    init(inMemory: Bool, cloud: Bool = true) {}
    func newBackgroundContext() -> NSManagedObjectContext { container.newBackgroundContext() }
    func openMissingStores() {}
}

/// The alarm follows the log in the background, where it would change what a
/// later test finds. The rules it follows are tested directly.
enum FeedAlerts {
    static func start() {}
    static func refresh(settingsChanged: Bool = false) {}
    static func settle() async {}
}
/// Puts timers on the Lock Screen, which needs ActivityKit. Its buttons' intents wait for it.
enum CareTimerActivities {
    static func settle() async {}
    static func tapped(_ timer: UUID, _ work: @MainActor () -> TimerTap.Answer) async {}
}

enum EntryIndex { static func refresh() {} }

/// Takes any bytes for a picture. The simulator draws and strips real ones.
enum PhotoStore { static func prepare(data: Data) -> EntryPhoto? { data.count > 1 ? EntryPhoto(full: data, thumb: data.prefix(1)) : nil } }

enum Keychain {
    private static var items: [String: Data] = [:]
    static func get(_ key: String) -> Data? { items[key] }
    static func set(_ data: Data, for key: String) { items[key] = data }
    static func delete(_ key: String) { items[key] = nil }
}

// MARK: Foundation, where Linux has less of it

#if !canImport(ObjectiveC)
func autoreleasepool<Result>(invoking body: () throws -> Result) rethrows -> Result { try body() }
#endif

struct LocalizedStringResource: ExpressibleByStringInterpolation, CustomStringConvertible, Hashable {
    let key: String
    init(stringLiteral value: String) { key = value }
    var description: String { key }
}
extension String { init(localized resource: LocalizedStringResource) { self = resource.key } }
protocol CustomLocalizedStringResourceConvertible { var localizedStringResource: LocalizedStringResource { get } }

// MARK: BackgroundTasks

final class BGTaskScheduler {
    static let shared = BGTaskScheduler()
    func cancel(taskRequestWithIdentifier identifier: String) {}
}

// MARK: SwiftUI, Combine and UIKit

struct Color: Hashable {
    enum RGBColorSpace { case sRGB }
    var red = 0.0, green = 0.0, blue = 0.0, opacity = 1.0
    init(_ space: RGBColorSpace, red: Double, green: Double, blue: Double, opacity: Double = 1) {
        (self.red, self.green, self.blue, self.opacity) = (red, green, blue, opacity)
    }
    init(uiColor: UIColor) { self.init(.sRGB, red: 0, green: 0, blue: 0) }
}
final class UIColor {
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    init(dynamicProvider: (UITraitCollection) -> UIColor) {}
}
enum UIUserInterfaceStyle { case unspecified, light, dark }
struct UITraitCollection { let userInterfaceStyle = UIUserInterfaceStyle.light }

protocol DynamicProperty {}
@propertyWrapper struct AppStorage<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) { self.wrappedValue = wrappedValue }
}

final class ObservableObjectPublisher { func send() {} }
protocol ObservableObject: AnyObject {}
extension ObservableObject { var objectWillChange: ObservableObjectPublisher { ObservableObjectPublisher() } }
@propertyWrapper struct Published<Value> { var wrappedValue: Value }

@MainActor final class UIApplication {
    enum State { case active, inactive, background }
    static let shared = UIApplication()
    var applicationState = State.active
    nonisolated static let didBecomeActiveNotification = Notification.Name("UIApplicationDidBecomeActive")
    nonisolated static let significantTimeChangeNotification = Notification.Name("UIApplicationSignificantTimeChange")
}

// MARK: CloudKit, with nothing shared

enum CKAccountStatus: Int { case couldNotDetermine, available, restricted, noAccount, temporarilyUnavailable }
final class CKShare {
    enum ParticipantPermission { case unknown, none, readOnly, readWrite }
    enum ParticipantRole { case unknown, owner, privateUser, publicUser }
    enum ParticipantAcceptanceStatus { case unknown, pending, accepted, removed }
    struct Participant { var permission = ParticipantPermission.readWrite, role = ParticipantRole.privateUser, acceptanceStatus = ParticipantAcceptanceStatus.accepted }
    var participants: [Participant] = []
    var currentUserParticipant: Participant?
}

// MARK: WidgetKit and ActivityKit

final class WidgetCenter { static let shared = WidgetCenter(); func reloadAllTimelines() {}; func reloadTimelines(ofKind: String) {} }
final class ControlCenter { static let shared = ControlCenter(); func reloadAllControls() {}; func reloadControls(ofKind: String) {} }

protocol ActivityAttributes: Codable, Hashable { associatedtype ContentState: Codable, Hashable }

// MARK: App Intents

struct IntentDialog: ExpressibleByStringInterpolation, CustomStringConvertible {
    let description: String
    init(stringLiteral value: String) { description = value }
    init(_ value: String) { description = value }
}
struct IntentDescription: ExpressibleByStringLiteral {
    init(stringLiteral: String) {}
    init(_ text: LocalizedStringResource, categoryName: LocalizedStringResource? = nil) {}
}
struct TypeDisplayRepresentation: ExpressibleByStringLiteral {
    init(stringLiteral: String) {}
    init(name: LocalizedStringResource) {}
}
struct DisplayRepresentation: ExpressibleByStringInterpolation {
    struct Image { init(systemName: String) {}; init(data: Data) {} }
    let title: LocalizedStringResource
    init(stringLiteral value: String) { title = LocalizedStringResource(stringLiteral: value) }
    init(title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil, image: Image? = nil, synonyms: [LocalizedStringResource] = []) { self.title = title }
}
protocol TypeDisplayRepresentable { static var typeDisplayRepresentation: TypeDisplayRepresentation { get } }
protocol AppEnum: TypeDisplayRepresentable, CaseIterable, Hashable { static var caseDisplayRepresentations: [Self: DisplayRepresentation] { get } }
protocol AppEntity: TypeDisplayRepresentable { associatedtype ID: Hashable; var id: ID { get }; var displayRepresentation: DisplayRepresentation { get } }
protocol EntityQuery { init() }
protocol EntityStringQuery: EntityQuery {}
@propertyWrapper final class EntityProperty<Value> {
    private var stored: Value?
    var wrappedValue: Value { get { stored! } set { stored = newValue } }
    init(title: LocalizedStringResource) {}
}
extension AppEntity { typealias Property = EntityProperty }

protocol IntentResult {}
protocol ProvidesDialog {}
protocol ReturnsValue<Value> { associatedtype Value }
struct IntentAnswer<Value>: IntentResult, ProvidesDialog, ReturnsValue { var value: Value; var dialog: IntentDialog? }
extension IntentResult {
    static func result<Value>(value: Value, dialog: IntentDialog? = nil) -> Self where Self == IntentAnswer<Value> { IntentAnswer(value: value, dialog: dialog) }
    static func result(dialog: IntentDialog? = nil) -> Self where Self == IntentAnswer<Never?> { IntentAnswer(value: nil, dialog: dialog) }
}
protocol ParameterSummary {}
struct IntentSummary<Intent>: ParameterSummary, ExpressibleByStringInterpolation {
    struct StringInterpolation: StringInterpolationProtocol {
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ text: String) {}
        mutating func appendInterpolation<Value>(_ parameter: KeyPath<Intent, IntentParameter<Value>>) {}
    }
    init(stringLiteral: String) {}
    init(stringInterpolation: StringInterpolation) {}
    init(_ summary: Self) {}
}
protocol AppIntent {
    associatedtype Answer: IntentResult
    init()
    static var title: LocalizedStringResource { get }
    func perform() async throws -> Answer
}
extension AppIntent { typealias Summary = IntentSummary<Self>; typealias Parameter = IntentParameter }
protocol LiveActivityIntent: AppIntent {}
protocol SetValueIntent: AppIntent {}
@propertyWrapper final class IntentParameter<Value> {
    enum DateKind { case date, time, dateTime }
    private var stored: Value?
    var wrappedValue: Value { get { stored! } set { stored = newValue } }
    var projectedValue: IntentParameter<Value> { self }
    init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, requestValueDialog: IntentDialog? = nil) {}
    init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, default value: Value, requestValueDialog: IntentDialog? = nil) { stored = value }
    init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, default value: Value, inclusiveRange: (Value, Value), requestValueDialog: IntentDialog? = nil) { stored = value }
    init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, inclusiveRange: (Value, Value), requestValueDialog: IntentDialog? = nil) {}
    init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, kind: DateKind, requestValueDialog: IntentDialog? = nil) where Value == Date {}
    init<Wrapped>(title: LocalizedStringResource, description: LocalizedStringResource? = nil, requestValueDialog: IntentDialog? = nil) where Value == Wrapped? { stored = .some(nil) }
    /// Nobody is there to answer.
    func requestDisambiguation<Wrapped>(among options: [Wrapped], dialog: IntentDialog? = nil) async throws -> Wrapped where Value == Wrapped? { throw CancellationError() }
}

// MARK: Notifications, which are never shown

class UNNotificationTrigger {}
final class UNTimeIntervalNotificationTrigger: UNNotificationTrigger {
    let timeInterval: TimeInterval, repeats: Bool
    init(timeInterval: TimeInterval, repeats: Bool) { (self.timeInterval, self.repeats) = (timeInterval, repeats) }
}
final class UNCalendarNotificationTrigger: UNNotificationTrigger {
    let dateComponents: DateComponents, repeats: Bool
    init(dateMatching: DateComponents, repeats: Bool) { (dateComponents, self.repeats) = (dateMatching, repeats) }
}
struct UNNotificationSound { static let `default` = UNNotificationSound() }
enum UNNotificationInterruptionLevel { case passive, active, timeSensitive, critical }
class UNNotificationContent {
    var title = "", subtitle = "", body = "", threadIdentifier = "", categoryIdentifier = "", relevanceScore = 0.0
    var userInfo: [AnyHashable: Any] = [:], sound: UNNotificationSound?, interruptionLevel = UNNotificationInterruptionLevel.active
}
final class UNMutableNotificationContent: UNNotificationContent {}
struct UNNotificationRequest { let identifier: String; let content: UNNotificationContent; let trigger: UNNotificationTrigger? }
struct UNAuthorizationOptions: OptionSet {
    let rawValue: Int
    static let badge = Self(rawValue: 1), sound = Self(rawValue: 2), alert = Self(rawValue: 4), provisional = Self(rawValue: 64)
}
enum UNAuthorizationStatus { case notDetermined, denied, authorized, provisional, ephemeral }
struct UNNotificationSettings { var authorizationStatus = UNAuthorizationStatus.authorized }
final class UNUserNotificationCenter {
    private static let shared = UNUserNotificationCenter()
    static func current() -> UNUserNotificationCenter { shared }
    private let lock = NSLock()
    private var pending: [UNNotificationRequest] = []
    func add(_ request: UNNotificationRequest, withCompletionHandler done: ((Error?) -> Void)? = nil) {
        lock.withLock { pending = pending.filter { $0.identifier != request.identifier } + [request] }
        done?(nil)
    }
    func add(_ request: UNNotificationRequest) async throws { add(request, withCompletionHandler: nil) }
    func removePendingNotificationRequests(withIdentifiers names: [String]) { lock.withLock { pending.removeAll { names.contains($0.identifier) } } }
    func pendingNotificationRequests() async -> [UNNotificationRequest] { lock.withLock { pending } }
    func removeDeliveredNotifications(withIdentifiers: [String]) {}
    func getPendingNotificationRequests(completionHandler: @escaping ([UNNotificationRequest]) -> Void) { completionHandler(lock.withLock { pending }) }
    func requestAuthorization(options: UNAuthorizationOptions, completionHandler: @escaping (Bool, Error?) -> Void) { completionHandler(true, nil) }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func notificationSettings() async -> UNNotificationSettings { UNNotificationSettings() }
}

// MARK: The watch, never paired from here

enum WCSessionActivationState { case notActivated, inactive, activated }
final class WCSessionUserInfoTransfer { var userInfo: [String: Any] = [:] }
protocol WCSessionDelegate: AnyObject {}
final class WCSession {
    static let `default` = WCSession()
    static func isSupported() -> Bool { false }
    weak var delegate: WCSessionDelegate?
    let activationState = WCSessionActivationState.notActivated
    let isPaired = false, isWatchAppInstalled = false, isReachable = false
    let outstandingUserInfoTransfers: [WCSessionUserInfoTransfer] = []
    func activate() {}
    func updateApplicationContext(_ payload: [String: Any]) throws {}
    @discardableResult func transferUserInfo(_ payload: [String: Any]) -> WCSessionUserInfoTransfer { WCSessionUserInfoTransfer() }
}
