import CoreData
import SwiftUI

/// The whole data model: the two managed object classes, the enums that give
/// their raw string columns meaning, the Core Data model built in code, and the
/// read-only conveniences every screen leans on to turn an entry into a title,
/// a colour and a duration. Compiled into the widget extension as well, so it
/// pulls in nothing the app alone has.

// MARK: Managed objects

@objc(Baby)
public final class Baby: NSManagedObject {
    @NSManaged public var id: UUID?
    @NSManaged public var name: String?
    /// Read it as a day, never as a moment; `ChildAge.birthday(picked:)` makes one.
    @NSManaged public var birthDate: Date?
    @NSManaged public var entries: NSSet?
    /// Who's on right now (a device id) and since when; nil means everyone.
    @NSManaged public var onDutyDeviceID: String?
    @NSManaged public var onDutyName: String?
    @NSManaged public var onDutySince: Date?
    /// JSON list of shift blocks; see `Shifts`.
    @NSManaged public var shiftsJSON: String?
}

@objc(LogEntry)
public final class LogEntry: NSManagedObject {
    @NSManaged public var id: UUID?
    @NSManaged public var kindRaw: String?
    @NSManaged public var startedAt: Date?
    @NSManaged public var endedAt: Date?
    @NSManaged public var amountML: Double
    @NSManaged public var sideRaw: String?
    @NSManaged public var diaperRaw: String?
    @NSManaged public var note: String?
    @NSManaged public var loggedBy: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var deviceID: String?
    @NSManaged public var weightGrams: Double
    @NSManaged public var lengthCM: Double
    @NSManaged public var headCM: Double
    @NSManaged public var temperatureC: Double
    @NSManaged public var label: String?
    /// A full-size JPEG (notes and milestones), kept out of the row as an
    /// external file so lists never read it; CloudKit carries it as a CKAsset.
    @NSManaged public var photo: Data?
    /// A small JPEG of the same picture, inline, for rows and previews.
    @NSManaged public var photoThumb: Data?
    @NSManaged public var baby: Baby?
}

// MARK: Entry kinds

enum EntryKind: String, CaseIterable, Identifiable, Sendable {
    case bottle, nursing, diaper, sleep, note
    case pumping, growth, medicine, tummyTime, bath, temperature, milestone
    case stash, solid, vaccine, checkup

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bottle: return "Bottle"
        case .nursing: return "Nursing"
        case .diaper: return "Diaper"
        case .sleep: return "Sleep"
        case .note: return "Note"
        case .pumping: return "Pumping"
        case .growth: return "Growth"
        case .medicine: return "Medicine"
        case .tummyTime: return "Tummy time"
        case .bath: return "Bath"
        case .temperature: return "Temperature"
        case .milestone: return "Milestone"
        case .stash: return "Milk stash"
        case .solid: return "Solid food"
        case .vaccine: return "Vaccine"
        case .checkup: return "Checkup"
        }
    }
    var symbol: String {
        switch self {
        case .bottle: return "waterbottle.fill"
        case .nursing: return "heart.fill"
        case .diaper: return "drop.fill"
        case .sleep: return "moon.zzz.fill"
        case .note: return "note.text"
        case .pumping: return "arrow.down.to.line.circle.fill"
        case .growth: return "chart.line.uptrend.xyaxis"
        case .medicine: return "pills.fill"
        case .tummyTime: return "figure.child"
        case .bath: return "bathtub.fill"
        case .temperature: return "thermometer.medium"
        case .milestone: return "star.fill"
        case .stash: return "snowflake"
        case .solid: return "fork.knife"
        case .vaccine: return "syringe.fill"
        case .checkup: return "stethoscope"
        }
    }
    var color: Color {
        switch self {
        case .bottle: return MinaTheme.bottle
        case .nursing: return MinaTheme.nursing
        case .diaper: return MinaTheme.diaper
        case .sleep: return MinaTheme.sleep
        case .note: return MinaTheme.note
        case .pumping: return MinaTheme.nursing
        case .growth: return MinaTheme.accent
        case .medicine: return MinaTheme.warning
        case .tummyTime: return MinaTheme.diaper
        case .bath: return MinaTheme.sleep
        case .temperature: return MinaTheme.danger
        case .milestone: return MinaTheme.warning
        case .stash: return MinaTheme.bottle
        case .solid: return MinaTheme.diaperDirty
        case .vaccine, .checkup: return MinaTheme.note
        }
    }
    var isFeed: Bool { self == .bottle || self == .nursing }
    /// What the alarm is set by: her feeds, and whether she is back to her birth weight.
    var setsTheAlarm: Bool { isFeed || self == .growth }
    /// Kinds with a start and an end.
    var isTimed: Bool { self == .sleep || self == .nursing || self == .tummyTime }
    /// The "More" menu on Today, in order.
    static let extras: [EntryKind] = [.pumping, .stash, .solid, .growth, .medicine, .tummyTime, .bath, .temperature]
}

/// Keeps a solid-food name and its common-allergen tags in the existing
/// `label` column, avoiding a CloudKit schema migration for this feature.
enum SolidMetadata {
    private static let separator = "\u{1F}"

    static func encode(food: String, allergens: [String]) -> String {
        let cleanFood = food.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAllergens = allergens.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.sorted()
        return cleanFood + separator + cleanAllergens.joined(separator: ",")
    }

    static func decode(_ label: String?) -> (food: String, allergens: [String]) {
        let parts = (label ?? "").components(separatedBy: separator)
        let food = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let allergens = parts.dropFirst().joined(separator: separator).split(separator: ",").map(String.init).filter { !$0.isEmpty }
        return (food, allergens)
    }
}

// Sendable is spelled out here, not inferred: `AppEnum` in Intents.swift
// implies it, and Swift wants the conformance in the file that declares the
// enum. The enums have to stay in this file because the widget target compiles
// it and not Intents.swift.
enum NursingSide: String, CaseIterable, Identifiable, Sendable {
    case left, right, both
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum DiaperKind: String, CaseIterable, Identifiable, Sendable {
    case wet, dirty, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wet: return "Wet"
        case .dirty: return "Dirty"
        case .both: return "Wet & dirty"
        }
    }
}

/// A picture ready to store: the full JPEG and the inline thumbnail, both
/// already downscaled and stripped by `PhotoStore` (app only; the widget
/// compiles this file and just carries the value).
struct EntryPhoto: Equatable, Sendable {
    let full: Data
    let thumb: Data
}

// MARK: The model

/// The Core Data model, built in code so there is no .xcdatamodeld to keep in
/// sync. Every attribute is optional or defaulted, which CloudKit requires.
enum MinaModel {
    static let model: NSManagedObjectModel = {
        let baby = NSEntityDescription()
        baby.name = "Baby"
        baby.managedObjectClassName = "Baby"

        let entry = NSEntityDescription()
        entry.name = "LogEntry"
        entry.managedObjectClassName = "LogEntry"

        func attribute(_ name: String, _ type: NSAttributeType, defaultValue: Any? = nil, external: Bool = false) -> NSAttributeDescription {
            let attribute = NSAttributeDescription()
            attribute.name = name
            attribute.attributeType = type
            attribute.isOptional = true
            attribute.defaultValue = defaultValue
            attribute.allowsExternalBinaryDataStorage = external
            return attribute
        }

        let babyEntries = NSRelationshipDescription()
        babyEntries.name = "entries"
        babyEntries.destinationEntity = entry
        babyEntries.minCount = 0
        babyEntries.maxCount = 0
        babyEntries.deleteRule = .cascadeDeleteRule
        babyEntries.isOptional = true

        let entryBaby = NSRelationshipDescription()
        entryBaby.name = "baby"
        entryBaby.destinationEntity = baby
        entryBaby.minCount = 0
        entryBaby.maxCount = 1
        entryBaby.deleteRule = .nullifyDeleteRule
        entryBaby.isOptional = true

        babyEntries.inverseRelationship = entryBaby
        entryBaby.inverseRelationship = babyEntries

        baby.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("name", .stringAttributeType),
            attribute("birthDate", .dateAttributeType),
            attribute("onDutyDeviceID", .stringAttributeType),
            attribute("onDutyName", .stringAttributeType),
            attribute("onDutySince", .dateAttributeType),
            attribute("shiftsJSON", .stringAttributeType),
            babyEntries,
        ]
        entry.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("kindRaw", .stringAttributeType),
            attribute("startedAt", .dateAttributeType),
            attribute("endedAt", .dateAttributeType),
            attribute("amountML", .doubleAttributeType, defaultValue: 0.0),
            attribute("sideRaw", .stringAttributeType),
            attribute("diaperRaw", .stringAttributeType),
            attribute("note", .stringAttributeType),
            attribute("loggedBy", .stringAttributeType),
            attribute("createdAt", .dateAttributeType),
            attribute("deviceID", .stringAttributeType),
            attribute("weightGrams", .doubleAttributeType, defaultValue: 0.0),
            attribute("lengthCM", .doubleAttributeType, defaultValue: 0.0),
            attribute("headCM", .doubleAttributeType, defaultValue: 0.0),
            attribute("temperatureC", .doubleAttributeType, defaultValue: 0.0),
            attribute("label", .stringAttributeType),
            attribute("photo", .binaryDataAttributeType, external: true),
            attribute("photoThumb", .binaryDataAttributeType),
            entryBaby,
        ]

        let model = NSManagedObjectModel()
        model.entities = [baby, entry]
        return model
    }()
}

// MARK: Baby

extension Baby {
    static func request() -> NSFetchRequest<Baby> {
        let request = NSFetchRequest<Baby>(entityName: "Baby")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        return request
    }

    var displayName: String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Baby" : trimmed
    }

    /// "Both phones" and "your partner" would be wrong then.
    var hasManyPhones: Bool { id.map { Prefs.manyPhones.contains($0.uuidString) } ?? false }

    /// Whoever's phone it is that has no name. On the phone a log is shared from, the only
    /// other one is a partner's. On a phone it was shared with, a sitter may be reading.
    var unnamedOther: String { Self.unnamedOther(isGuest: PersistenceController.shared.isShared(self), hasManyPhones: hasManyPhones) }
    static func unnamedOther(isGuest: Bool, hasManyPhones: Bool) -> String { isGuest || hasManyPhones ? "someone else" : "your partner" }

    /// The same where a sentence begins.
    var unnamedOtherFirst: String { unnamedOther.prefix(1).uppercased() + unnamedOther.dropFirst() }

    /// "History", or "Mia's history" when there is another baby whose it could be.
    func title(_ screen: String, of babies: Int) -> String {
        babies > 1 ? "\(displayName)'s \(screen.lowercased())" : screen
    }

    func ageDays(on date: Date = .now, calendar: Calendar = .current) -> Int? {
        birthDate.map { ChildAge.days(birthDate: $0, on: date, calendar: calendar) }
    }

    func guideStage(on date: Date = .now, calendar: Calendar = .current) -> GuideStage? {
        birthDate.map { Guidance.stage(birthDate: $0, on: date, calendar: calendar) }
    }

    func ageDescription(on date: Date = .now, calendar: Calendar = .current) -> String {
        ChildAge.description(birthDate: birthDate, on: date, calendar: calendar)
    }
}

// MARK: Entries

extension LogEntry {
    static func request() -> NSFetchRequest<LogEntry> {
        let request = NSFetchRequest<LogEntry>(entityName: "LogEntry")
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false)]
        return request
    }

    /// Entries for one baby that started in [start, end). Pass no end for "onwards".
    static func request(for baby: Baby, from start: Date, to end: Date? = nil) -> NSFetchRequest<LogEntry> {
        let request = request()
        var predicates = [NSPredicate(format: "baby == %@", baby), NSPredicate(format: "startedAt >= %@", start as NSDate)]
        if let end { predicates.append(NSPredicate(format: "startedAt < %@", end as NSDate)) }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        return request
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw ?? "") ?? .note }
        set { kindRaw = newValue.rawValue }
    }
    var side: NursingSide? {
        get { sideRaw.flatMap(NursingSide.init(rawValue:)) }
        set { sideRaw = newValue?.rawValue }
    }
    var diaper: DiaperKind? {
        get { diaperRaw.flatMap(DiaperKind.init(rawValue:)) }
        set { diaperRaw = newValue?.rawValue }
    }
    var isOngoingSleep: Bool { kind == .sleep && endedAt == nil }
    var isOngoingNursing: Bool { kind == .nursing && endedAt == nil }

    func duration(now: Date = .now) -> TimeInterval? {
        guard let startedAt, kind.isTimed else { return nil }
        return max(0, (endedAt ?? openTimer(now: now)?.end ?? startedAt).timeIntervalSince(startedAt))
    }

    /// An open sleep or nursing entry by the rules the totals use: whether it is
    /// the one going right now, and when it ended if it isn't. The entry after
    /// it is all that takes, so a list never needs the whole log for one row.
    func openTimer(now: Date) -> (isRunning: Bool, end: Date)? {
        guard kind == .sleep || kind == .nursing, endedAt == nil, let startedAt else { return nil }
        // Nursing told to Siri on 1.1.1 has no side log. It was over when it was
        // logged, whatever came after, and a list can have hundreds of them.
        if kind == .nursing, OpenTimers.sideLog(of: self).isEmpty { return (false, startedAt) }
        var timers = [self]
        if let baby, let context = managedObjectContext {
            func fetch(_ when: String, limit: Int) -> [LogEntry] {
                let request = LogEntry.request()
                request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt \(when) %@", baby, kind.rawValue, startedAt as NSDate)
                request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: true)]
                request.fetchLimit = limit
                return (try? context.fetch(request)) ?? []
            }
            let next = fetch(">=", limit: 2)
            if !next.isEmpty { timers = next }
            // Two that began at the same moment hide the one after them.
            if next.count == 2, next.allSatisfy({ $0.startedAt == startedAt }) { timers = fetch("==", limit: 0) + fetch(">", limit: 1) }
        }
        let isRunning = OpenTimers.running(kind, in: timers) === self && now.timeIntervalSince(startedAt) <= OpenTimers.forgottenAfter
        return (isRunning, OpenTimers.end(of: self, in: timers, now: now))
    }

    var color: Color {
        if kind == .diaper, diaper == .dirty { return MinaTheme.diaperDirty }
        return kind.color
    }

    /// "Bottle · 4 oz", "Nursed · left · 15m", "Wet diaper", "Sleep · 1h 20m".
    func title(unit: VolumeUnit, now: Date = .now) -> String {
        switch kind {
        case .bottle:
            return amountML > 0 ? "Bottle · \(unit.format(ml: amountML))" : "Bottle"
        case .nursing:
            let timer = openTimer(now: now)
            var parts = [timer?.isRunning == true ? "Nursing" : "Nursed"]
            if let side { parts.append(side.title.lowercased()) }
            if let startedAt, let end = endedAt ?? timer?.end, end > startedAt { parts.append(Format.duration(end.timeIntervalSince(startedAt))) }
            return parts.joined(separator: " · ")
        case .diaper:
            return "\(diaper?.title ?? "Wet") diaper"
        case .sleep:
            let timer = openTimer(now: now)
            let start = startedAt ?? now, end = endedAt ?? timer?.end ?? start
            if timer?.isRunning == true { return "Sleeping · \(Format.duration(end.timeIntervalSince(start)))" }
            // No length means nobody knows it: "<1m" would be a guess.
            return end > start ? "Sleep · \(Format.duration(end.timeIntervalSince(start)))" : "Sleep"
        case .note:
            let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? (hasPhoto ? "Photo" : "Note") : text
        case .pumping:
            var parts = ["Pumped"]
            if amountML > 0 { parts.append(unit.format(ml: amountML)) }
            if let side { parts.append(side.title.lowercased()) }
            return parts.joined(separator: " · ")
        case .growth:
            let parts = [Measure.weight(grams: weightGrams), Measure.length(cm: lengthCM, label: ""), Measure.length(cm: headCM, label: "head")]
                .compactMap { $0 }
            return parts.isEmpty ? "Growth" : parts.joined(separator: " · ")
        case .medicine:
            let name = (label ?? "").trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "Medicine" : name
        case .tummyTime:
            if let seconds = duration(now: now), seconds > 0 { return "Tummy time · \(Format.duration(seconds))" }
            return "Tummy time"
        case .bath:
            return "Bath"
        case .temperature:
            return temperatureC > 0 ? "Temperature · \(Measure.temperature(celsius: temperatureC))" : "Temperature"
        case .milestone:
            let text = (label ?? "").trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? "Milestone" : "★ \(text)"
        case .stash:
            let action = amountML < 0 ? "Used from stash" : "Added to stash"
            return amountML == 0 ? "Milk stash adjustment" : "\(action) · \(unit.format(ml: abs(amountML)))"
        case .solid:
            let solid = SolidMetadata.decode(label)
            return solid.food.isEmpty ? "Solid food" : solid.food
        case .vaccine:
            let text = (label ?? "").trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? "Vaccine" : text
        case .checkup:
            let text = (label ?? "").trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? "Checkup" : text
        }
    }

    /// The second line under a row: the note, or who logged it.
    var subtitle: String? {
        if kind == .nursing, !isOngoingNursing, let label, !label.isEmpty, !label.contains(":") { return label }
        if kind == .solid {
            let allergens = SolidMetadata.decode(label).allergens
            if !allergens.isEmpty { return "Allergens: " + allergens.joined(separator: ", ") }
        }
        if kind != .note, let note, !note.trimmingCharacters(in: .whitespaces).isEmpty { return note }
        if let visitMark { return [visitMark.rawValue, byline].compactMap { $0 }.joined(separator: " · ") }
        return byline
    }

    var byline: String? {
        if let loggedBy, !loggedBy.isEmpty { return "by \(loggedBy)" }
        if isFromPartner { return "by \(baby?.unnamedOther ?? "your partner")" }
        return nil
    }

    var isFromPartner: Bool {
        guard let deviceID else { return false }
        return deviceID != Prefs.deviceID
    }

    /// Reads only the inline thumbnail, so a list can ask without pulling
    /// the full picture off disk.
    var hasPhoto: Bool { photoThumb != nil }
}

// `id` is the UUID attribute, set on every insert, which is all Identifiable needs.
extension LogEntry: Identifiable {}
/// The mark that makes a note a question for the pediatrician (`VisitQuestion`).
///
/// It is in `label`, which notes never used. A partner may still have 1.1.1: it shows
/// such a note as a note, puts the mark back as it was when it saves an edit, and has it
/// in its backups. These words are in logs, files and spreadsheets from now on, so they
/// can't be changed.
enum VisitMark: String {
    case open = "For the next visit"
    case answered = "Answered"
}

extension LogEntry {
    /// By the stored kind: one from a newer version reads as a note, and its label is something else.
    var visitMark: VisitMark? { kindRaw == EntryKind.note.rawValue ? label.flatMap(VisitMark.init(rawValue:)) : nil }
}

extension Baby: Identifiable {}

// MARK: Measurements

/// Growth and temperature follow the body unit (Settings → Units): pounds and
/// ounces, inches and °F, or kilograms, centimetres and °C.
enum Measure {
    static let gramsPerOunce = 28.3495
    static let cmPerInch = 2.54

    static func weight(grams: Double, unit: BodyUnit = Prefs.bodyUnit) -> String? {
        guard grams > 0 else { return nil }
        if unit.isImperial {
            // Rounded before it is split, or 3175 g reads "6 lb 16 oz".
            let tenths = Int((grams / gramsPerOunce * 10).rounded())
            return "\(tenths / 160) lb \(VolumeUnit.trim(Double(tenths % 160) / 10)) oz"
        }
        return "\(VolumeUnit.trim((grams / 1000 * 100).rounded() / 100)) kg"
    }

    static func length(cm: Double, unit: BodyUnit = Prefs.bodyUnit, label: String) -> String? {
        guard cm > 0 else { return nil }
        let text = unit.isImperial ? "\(VolumeUnit.trim((cm / cmPerInch * 4).rounded() / 4)) in" : "\(VolumeUnit.trim((cm * 10).rounded() / 10)) cm"
        return label.isEmpty ? text : "\(label) \(text)"
    }

    static func temperatureValue(celsius: Double, imperial: Bool) -> Double {
        let value = imperial ? celsius * 9 / 5 + 32 : celsius
        return (value * 10).rounded() / 10
    }

    static func temperature(celsius: Double, unit: BodyUnit = Prefs.bodyUnit) -> String {
        let value = temperatureValue(celsius: celsius, imperial: unit.isImperial)
        return "\(VolumeUnit.trim(value)) \(unit.isImperial ? "°F" : "°C")"
    }

    /// Back from what a stepper shows to what the entry stores.
    static func celsius(fromDisplay value: Double, unit: BodyUnit = Prefs.bodyUnit) -> Double { unit.isImperial ? (value - 32) * 5 / 9 : value }
    static func cm(fromDisplay value: Double, unit: BodyUnit = Prefs.bodyUnit) -> Double { unit.isImperial ? value * cmPerInch : value }
}
