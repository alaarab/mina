// Compiled only by scripts/test-age-core.py, in place of the Apple frameworks
// that Mina's log maths touches in passing (a row's colour, a fetch request it
// never runs). Just enough for the real sources to type-check: nothing here
// stores, fetches, schedules or draws, so a test that needs any of that belongs
// in the simulator run.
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

// MARK: Core Data

open class NSManagedObject: NSObject {
    public init(entity: NSEntityDescription, insertInto context: NSManagedObjectContext?) {}
}

public final class NSManagedObjectContext { func save() throws {} }

public class NSPropertyDescription { var name = ""; var isOptional = false }

public final class NSEntityDescription: NSPropertyDescription {
    var managedObjectClassName = ""
    var properties: [NSPropertyDescription] = []
}

enum NSAttributeType { case UUIDAttributeType, stringAttributeType, dateAttributeType, doubleAttributeType, binaryDataAttributeType }

final class NSAttributeDescription: NSPropertyDescription {
    var attributeType = NSAttributeType.stringAttributeType
    var defaultValue: Any?
    var allowsExternalBinaryDataStorage = false
}

enum NSDeleteRule { case cascadeDeleteRule, nullifyDeleteRule }

final class NSRelationshipDescription: NSPropertyDescription {
    var destinationEntity: NSEntityDescription?
    var inverseRelationship: NSRelationshipDescription?
    var minCount = 0, maxCount = 0
    var deleteRule = NSDeleteRule.nullifyDeleteRule
}

final class NSManagedObjectModel {
    var entities: [NSEntityDescription] = []
    var entitiesByName: [String: NSEntityDescription] { Dictionary(uniqueKeysWithValues: entities.map { ($0.name, $0) }) }
}

class NSPredicate { init(format: String, _ arguments: Any...) {} }
final class NSCompoundPredicate: NSPredicate { init(andPredicateWithSubpredicates: [NSPredicate]) { super.init(format: "") } }
struct NSSortDescriptor { init(key: String, ascending: Bool) {} }

final class NSFetchRequest<Result> {
    var predicate: NSPredicate?
    var sortDescriptors: [NSSortDescriptor]?
    var fetchLimit = 0
    init(entityName: String) {}
}

// MARK: Alerts, which never fire from here

enum FeedAlarm { static func cancel() {} }
enum Reminders { static func scheduleFeed(_ prediction: FeedPrediction?, babyName: String, now: Date = .now) {} }
