import Foundation
import SwiftUI

/// Everything the app remembers between launches, and the unit system that
/// shapes how amounts are typed and read back. Both live in the App Group so
/// the widgets, the Siri intents and the app itself agree on a bottle size and
/// on which phone logged what.

// MARK: Units

enum VolumeUnit: String, CaseIterable, Identifiable {
    case ounces, milliliters

    var id: String { rawValue }
    static let millilitersPerOunce = 29.5735

    var symbol: String { self == .ounces ? "oz" : "ml" }
    var title: String { self == .ounces ? "Ounces" : "Milliliters" }
    /// One tap on a stepper, in the display unit.
    var step: Double { self == .ounces ? 0.5 : 1 }
    var maximum: Double { self == .ounces ? 20 : 600 }
    var quickPicks: [Double] { self == .ounces ? [2, 3, 4, 5, 6] : [60, 90, 120, 150, 180] }

    func display(ml: Double) -> Double { self == .ounces ? ml / Self.millilitersPerOunce : ml }
    func milliliters(fromDisplay value: Double) -> Double { self == .ounces ? value * Self.millilitersPerOunce : value }

    /// "4 oz", "4.5 oz", "120 ml". Ounces round to the nearest quarter.
    func format(ml: Double) -> String {
        let value = display(ml: ml)
        switch self {
        case .ounces: return "\(Self.trim((value * 4).rounded() / 4)) oz"
        case .milliliters: return "\(Int(value.rounded())) ml"
        }
    }

    static func trim(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

// MARK: Stored settings

/// Features that exist in the code but aren't shown in this release.
enum FeatureFlags {
    /// The Nanit import talks to Nanit's private API. Off for App Store builds;
    /// flip on for personal builds.
    static let nanit = false
}

/// Weight, length and temperature units, separate from the bottle unit so a
/// millilitre household can still weigh in pounds and ounces.
enum BodyUnit: String, CaseIterable, Identifiable {
    case imperial, metric
    var id: String { rawValue }
    var title: String { self == .imperial ? "lb / oz, in, °F" : "kg, cm, °C" }
    var isImperial: Bool { self == .imperial }
}

/// Settings shared between the app and its widgets through the App Group.
enum Prefs {
    static let appGroup = Bundle.main.bundleIdentifier?.hasSuffix(".recovery") == true ? "group.com.alaarab.mina.recovery" : "group.com.alaarab.mina"
    static let unitKey = "volumeUnit"
    static let bodyUnitKey = "bodyUnit"
    static let nameKey = "yourName"
    static let lastBottleKey = "lastBottleML"
    static let lastBottleBabyKey = "lastBottleML.baby"
    static var lastBottleBabyID: UUID? { defaults.string(forKey: lastBottleBabyKey).flatMap(UUID.init(uuidString:)) }
    /// That amount, while it is Mina's own: no bottle was logged on this phone yet.
    static let guessedBottleKey = "lastBottleML.guessed"
    static let partnerAlertsKey = "partnerAlerts"
    static let deviceIDKey = "deviceID"
    static let lastNursingSideKey = "lastNursingSide"
    static let selectedBabyKey = "selectedBaby"
    static let shownBabyKey = "shownBaby"
    /// The babies whose log more than two phones have, with a grandparent, a
    /// sitter or an iPad. Kept up by `FeedAlerts`.
    static let manyPhonesKey = "log.manyPhones"
    static var manyPhones: [String] {
        get { defaults.stringArray(forKey: manyPhonesKey) ?? [] }
        set { if newValue != manyPhones { defaults.set(newValue, forKey: manyPhonesKey) } }
    }
    /// Set when Mina is installed, and when iCloud starts on an empty log, until
    /// it has brought all of the parent's own.
    static let ownLogArrivingKey = "ownLog.isArriving"

    /// `-fresh-install` starts a Debug build on an empty log and without
    /// settings, beside what the simulator already holds: a folder for the log,
    /// whose name is also that of the settings. For the UI test of a family's
    /// first minutes.
    static let freshInstall: URL? = {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-fresh-install") else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fresh-install-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
        #else
        return nil
        #endif
    }()

    static let defaults: UserDefaults = {
        let group = UserDefaults(suiteName: freshInstall?.lastPathComponent ?? appGroup) ?? .standard
        // Early builds kept these in the standard domain; carry them over once.
        for key in [unitKey, nameKey, lastBottleKey] where group.object(forKey: key) == nil {
            if let value = UserDefaults.standard.object(forKey: key) { group.set(value, forKey: key) }
        }
        return group
    }()

    static var unit: VolumeUnit {
        VolumeUnit(rawValue: defaults.string(forKey: unitKey) ?? "") ?? .ounces
    }
    /// Defaults to pounds and ounces regardless of the bottle unit.
    static var bodyUnit: BodyUnit {
        BodyUnit(rawValue: defaults.string(forKey: bodyUnitKey) ?? "") ?? .imperial
    }
    static var yourName: String {
        (defaults.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespaces)
    }
    /// For a phone with one child. `Logbook.bottleML(for:in:)` is right with more.
    static var lastBottleML: Double {
        let stored = defaults.double(forKey: lastBottleKey)
        return stored > 0 ? stored : anyBottleML
    }
    /// A round number until there is one: 3 oz reads as "89 ml".
    static var anyBottleML: Double { unit == .ounces ? 3 * VolumeUnit.millilitersPerOunce : 90 }
    static func rememberBottle(ml: Double, for babyID: UUID? = nil) {
        defaults.set(babyID?.uuidString, forKey: lastBottleBabyKey)
        defaults.set(ml, forKey: lastBottleKey)
        if defaults.object(forKey: guessedBottleKey) != nil { defaults.removeObject(forKey: guessedBottleKey) }
    }
    /// Whom this phone rings and reminds for, where a parent has said: [baby id: yes or no].
    static let feedAlertChoicesKey = "feedAlarmChildren"
    static var feedAlertChoices: [String: Bool] {
        get { defaults.dictionary(forKey: feedAlertChoicesKey) as? [String: Bool] ?? [:] }
        set { defaults.set(newValue, forKey: feedAlertChoicesKey) }
    }
    /// The side she finished on last time, so the next feed can start on the other.
    static var lastNursingSide: NursingSide? {
        get { defaults.string(forKey: lastNursingSideKey).flatMap(NursingSide.init(rawValue:)) }
        set { defaults.set(newValue?.rawValue, forKey: lastNursingSideKey) }
    }
    static var suggestedNursingSide: NursingSide {
        switch lastNursingSide {
        case .left: return .right
        case .right: return .left
        default: return .left
        }
    }

    /// Which baby the app shows when there's more than one (twins, a second child).
    static var selectedBabyID: UUID? {
        get { defaults.string(forKey: selectedBabyKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: selectedBabyKey) }
    }

    /// The baby last on screen, for as long as none has been picked.
    static var shownBabyID: UUID? {
        get { defaults.string(forKey: shownBabyKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: shownBabyKey) }
    }

    static var partnerAlerts: Bool {
        defaults.object(forKey: partnerAlertsKey) == nil ? true : defaults.bool(forKey: partnerAlertsKey)
    }

    /// Stable per-phone id, stamped on every entry so a phone can tell its own
    /// entries from its partner's without either parent typing a name.
    static var deviceID: String { deviceID(in: defaults, copy: deviceIDCopy) }

    /// Missing settings are not always a new phone. A widget drawn on the Lock
    /// Screen after a restart, before the first unlock, can't read them, and may
    /// go on without them. Its next tap would have given this phone a new id,
    /// and every entry logged here so far would have become the partner's.
    static func deviceID(in defaults: UserDefaults, copy: URL?) -> String {
        if let existing = defaults.string(forKey: deviceIDKey) { return existing }
        // Not written back: see `areMissing`.
        if let id = copy.flatMap(readDeviceID) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: deviceIDKey)
        copyDeviceID(id, to: copy)
        return id
    }

    /// This phone has settings, but this process can't read them. Then "no baby
    /// was picked" isn't true either, it is only not known. The app leaves a
    /// device id in the settings at every start, so none there tells.
    static var areMissing: Bool { areMissing(in: defaults, copy: deviceIDCopy) }

    static func areMissing(in defaults: UserDefaults, copy: URL?) -> Bool {
        defaults.string(forKey: deviceIDKey) == nil && copy.flatMap(readDeviceID) != nil
    }

    /// Called when the app has started and the log is open. `waited` if it
    /// wasn't at first: the phone was still locked. Without that, settings that
    /// are missing are gone, and this phone goes on with new ones.
    static func keepDeviceID(waited: Bool, in defaults: UserDefaults = defaults, copy: URL? = deviceIDCopy) {
        let id = deviceID(in: defaults, copy: copy)
        copyDeviceID(id, to: copy)
        if !waited, defaults.string(forKey: deviceIDKey) == nil { defaults.set(id, forKey: deviceIDKey) }
    }

    static func copyDeviceID(_ id: String, to copy: URL?) {
        guard let copy, readDeviceID(copy) != id else { return }
        // A random number that says nothing about anyone, and the one file that
        // has to be readable while the phone is still locked.
        try? Data(id.utf8).write(to: copy, options: [.atomic, .noFileProtection])
    }

    private static func readDeviceID(_ copy: URL) -> String? {
        (try? Data(contentsOf: copy)).flatMap { String(data: $0, encoding: .utf8) }.flatMap(UUID.init(uuidString:))?.uuidString
    }

    #if os(iOS)
    static var deviceIDCopy = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("device-id")
    #else
    static var deviceIDCopy: URL?   // The tests that run off a phone.
    #endif
}

// MARK: First units

extension Prefs {
    /// The unit settings that are still a first guess, not yet anyone's habit,
    /// with the guess: a setting that no longer matches was changed by hand.
    static let guessedUnitsKey = "units.guessed"

    /// Ounces, pounds and °F in the United States, milliliters, kilograms and °C
    /// elsewhere, going by the phone's region and its Measurement System setting.
    /// That includes the UK, which mixes them: the NHS doses formula in ml per
    /// kg, clinics weigh babies in kg, and "oz" here is the US ounce, 4% more
    /// than a British one.
    static func regionalUnits(_ locale: Locale = .current) -> (volume: VolumeUnit, body: BodyUnit) {
        // Foundation counts the US territories as metric; their bottles and scales are American.
        let territories: Set = ["AS", "GU", "MP", "PR", "VI"]
        let american = locale.measurementSystem == .us || territories.contains(locale.region?.identifier ?? "")
        return american ? (.ounces, .imperial) : (.milliliters, .metric)
    }

    /// Writes down a new install's units. Every version up to 1.1.1 read a
    /// missing setting as ounces and pounds without saving it, and still does:
    /// a phone that has run Mina before is left exactly as it is.
    ///
    /// Called just before the log's file is first made, by whichever gets there
    /// first: the app, a widget or Siri. The file is what tells the two apart. It
    /// can be seen before the first unlock after a restart, when every setting
    /// reads as missing.
    static func startUnits(newInstall: Bool, locale: Locale = .current, in settings: @autoclosure () -> UserDefaults = Prefs.defaults) {
        guard newInstall else { return }
        let defaults = settings()
        guard [unitKey, bodyUnitKey, deviceIDKey].allSatisfy({ defaults.object(forKey: $0) == nil }) else { return }
        let units = regionalUnits(locale)
        let guess = [unitKey: units.volume.rawValue, bodyUnitKey: units.body.rawValue]
        for (key, unit) in guess { defaults.set(unit, forKey: key) }
        defaults.set(guess, forKey: guessedUnitsKey)
    }

    /// The guess stands. Someone starting a log here has seen these units.
    static func keepUnits() { defaults.removeObject(forKey: guessedUnitsKey) }
}

/// The chosen bottle unit, read straight into a view and kept live when
/// Settings changes it: `@StoredVolumeUnit private var unit`. Wraps the
/// `@AppStorage` string so no screen has to decode the raw value itself.
@propertyWrapper
struct StoredVolumeUnit: DynamicProperty {
    @AppStorage(Prefs.unitKey, store: Prefs.defaults) private var raw = VolumeUnit.ounces.rawValue

    var wrappedValue: VolumeUnit { VolumeUnit(rawValue: raw) ?? .ounces }
}
