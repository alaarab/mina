// Compiled only by scripts/test-age-core.py: as much of Core Data as Logbook and
// Backup lean on, in memory, so their real code runs off a Mac.
//
// It follows Core Data where the log's own logic could go wrong: a change waits
// in its context until a save, a failed one is still there until a rollback,
// other contexts see only what was saved, nil sorts first and matches no
// comparison, and deleting a baby deletes her entries because MinaModel says so.
// Entities, defaults and delete rules are read from MinaModel itself. Anything
// it doesn't model stops the run, so a test can't pass by being ignored.
//
// What it can't tell you, and the simulator run can: how SQLite runs a predicate
// with OR, CONTAINS or LIKE, what is on disk afterwards, how CloudKit or two
// threads merge, and whether the real frameworks accept the calls.
import Foundation

// MARK: The model

public class NSPropertyDescription { var name = ""; var isOptional = false }

public final class NSEntityDescription: NSPropertyDescription {
    var managedObjectClassName = ""
    var properties: [NSPropertyDescription] = []

    static func insertNewObject(forEntityName name: String, into context: NSManagedObjectContext) -> NSManagedObject {
        guard let entity = MinaModel.model.entitiesByName[name] else { fatalError("no entity \(name)") }
        return entity.objectClass.init(entity: entity, insertInto: context)
    }
    fileprivate var objectClass: NSManagedObject.Type {
        guard let type = NSClassFromString("Mina.\(managedObjectClassName)") as? NSManagedObject.Type else { fatalError("no class \(managedObjectClassName)") }
        return type
    }
    fileprivate var defaults: [String: Any] {
        Dictionary(uniqueKeysWithValues: properties.compactMap { property in (property as? NSAttributeDescription)?.defaultValue.map { (property.name, $0) } })
    }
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

// MARK: Objects

public final class NSPersistentStore: NSObject {
    fileprivate var rows: [(id: NSManagedObjectID, values: [String: Any])] = []
    /// Goes up with every save.
    fileprivate var version = 0
}

final class NSPersistentStoreCoordinator { let persistentStores = [NSPersistentStore()] }

public final class NSManagedObjectID: NSObject {
    fileprivate(set) var persistentStore: NSPersistentStore?
    let entity: NSEntityDescription
    private let number = UUID()
    init(_ entity: NSEntityDescription) { self.entity = entity }
    /// Until its first save, and then it goes by another name.
    var isTemporaryID: Bool { persistentStore == nil }
    func uriRepresentation() -> URL { URL(string: "x-coredata://\(isTemporaryID ? "" : "store")/\(entity.name)/\(isTemporaryID ? "t" : "p")\(number)")! }
}

open class NSManagedObject: NSObject {
    public fileprivate(set) var objectID: NSManagedObjectID
    public fileprivate(set) weak var managedObjectContext: NSManagedObjectContext?
    /// Everything here has its data.
    var isFault: Bool { false }
    public fileprivate(set) var isDeleted = false
    var entity: NSEntityDescription { objectID.entity }
    fileprivate var values: [String: Any]
    fileprivate var changed: Set<String> = []
    fileprivate var isInserted: Bool
    var hasChanges: Bool { isInserted || isDeleted || !changed.isEmpty }

    public required init(entity: NSEntityDescription, insertInto context: NSManagedObjectContext?) {
        objectID = NSManagedObjectID(entity)
        values = entity.defaults
        isInserted = context != nil
        super.init()
        managedObjectContext = context
        context?.registered.append(self)
        context?.hasUnprocessed = true
    }

    convenience init(context: NSManagedObjectContext) {
        self.init(entity: MinaModel.model.entitiesByName["\(Self.self)"]!, insertInto: context)
    }

    // `@NSManaged` properties are rewritten to call these.
    func managed<T>(_ key: String) -> T? { read(key).map { $0 as! T } }
    func managed(_ key: String) -> Double { read(key) as! Double }
    private func read(_ key: String) -> Any? {
        guard let property = entity.properties.first(where: { $0.name == key }) else { fatalError("\(entity.name) has no \(key) in MinaModel") }
        guard (property as? NSRelationshipDescription)?.maxCount != 0 else { fatalError("to-many \(key) isn't modelled; fetch instead") }
        return values[key]
    }
    func setManaged(_ key: String, _ value: Any?) {
        _ = read(key)
        if let other = value as? NSManagedObject { precondition(other.managedObjectContext === managedObjectContext, "\(key) belongs to another context") }
        values[key] = value
        changed.insert(key)
        managedObjectContext?.hasUnprocessed = true
    }
}

// MARK: Contexts

extension Notification.Name {
    static let NSManagedObjectContextDidSave = Notification.Name("NSManagedObjectContextDidSave")
    /// As in Core Data, a change made here is only told once it is processed: by a
    /// fetch, a save or, on the main queue, when the run loop gets round to it.
    static let NSManagedObjectContextObjectsDidChange = Notification.Name("NSManagedObjectContextObjectsDidChange")
    /// Told of every merge, also when nothing loaded in the context has changed.
    static let NSManagedObjectContextDidMergeChangesObjectIDs = Notification.Name("NSManagedObjectContextDidMergeChangesObjectIDs")
}

enum NSManagedObjectContextConcurrencyType { case mainQueueConcurrencyType, privateQueueConcurrencyType }

open class NSManagedObjectContext: NSObject {
    var persistentStoreCoordinator: NSPersistentStoreCoordinator?
    fileprivate var registered: [NSManagedObject] = []
    fileprivate var hasUnprocessed = false
    /// What was in the stores when this context last took them in.
    private var seen: [Int] = []
    private var merging: NSObjectProtocol?
    /// Real merges come a moment after the save, on the context's own queue.
    var automaticallyMergesChangesFromParent = false {
        didSet {
            merging.map(NotificationCenter.default.removeObserver)
            merging = automaticallyMergesChangesFromParent ? NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: nil) { [weak self] note in
                guard let self, let other = note.object as? NSManagedObjectContext, other !== self, other.persistentStoreCoordinator === persistentStoreCoordinator else { return }
                catchUp()
                NotificationCenter.default.post(name: .NSManagedObjectContextDidMergeChangesObjectIDs, object: self)
            } : nil
        }
    }
    deinit { merging.map(NotificationCenter.default.removeObserver) }

    func processPendingChanges() {
        guard hasUnprocessed else { return }
        hasUnprocessed = false
        NotificationCenter.default.post(name: .NSManagedObjectContextObjectsDidChange, object: self)
    }

    /// What fetches took out of the store since the first was turned on, for the
    /// tests that count it. Without that, Core Data lets go of what nobody holds.
    /// Core Data raises when it is changed with something loaded, and so does this.
    var retainsRegisteredObjects = false { didSet { precondition(!hasLoaded, "set it before the first fetch"); registeredObjects = [] } }
    private var hasLoaded = false
    private(set) var registeredObjects: Set<NSManagedObject> = []

    init(concurrencyType: NSManagedObjectContextConcurrencyType) {}

    var hasChanges: Bool { registered.contains(where: \.hasChanges) }

    func assign(_ object: NSManagedObject, to store: NSPersistentStore) { object.objectID.persistentStore = store }
    /// Ids here are permanent from the start, and `assign` has named the store.
    func obtainPermanentIDs(for objects: [NSManagedObject]) throws {}

    func delete(_ object: NSManagedObject) {
        catchUp()
        object.isDeleted = true
        hasUnprocessed = true
        for case let relationship as NSRelationshipDescription in object.entity.properties where relationship.deleteRule == .cascadeDeleteRule {
            for child in registered where !child.isDeleted && child.values[relationship.inverseRelationship!.name] as? NSManagedObject === object { delete(child) }
        }
    }

    func save() throws {
        guard hasChanges else { return }
        processPendingChanges()
        for object in registered where object.isDeleted {
            object.objectID.persistentStore?.rows.removeAll { $0.id == object.objectID }
            forget(object)
        }
        // Ids first: an entry's row names its baby's, which may be as new.
        for object in registered where object.objectID.persistentStore == nil { object.objectID.persistentStore = persistentStoreCoordinator!.persistentStores[0] }
        for object in registered where object.isInserted || !object.changed.isEmpty {
            let store = object.objectID.persistentStore!
            let row = object.values.filter { object.isInserted || object.changed.contains($0.key) }.mapValues { value -> Any in
                guard let other = value as? NSManagedObject else { return value }
                precondition(other.objectID.persistentStore === store, "a relationship can't cross stores")
                return other.objectID
            }
            if let index = store.rows.firstIndex(where: { $0.id == object.objectID }) {
                for key in object.changed { store.rows[index].values[key] = row[key] }
            } else {
                store.rows.append((object.objectID, row))
            }
            object.isInserted = false
            object.changed = []
        }
        for store in persistentStoreCoordinator!.persistentStores { store.version += 1 }
        seen = persistentStoreCoordinator!.persistentStores.map(\.version)
        NotificationCenter.default.post(name: .NSManagedObjectContextDidSave, object: self)
    }

    func rollback() {
        for object in registered where object.isInserted { forget(object) }
        for object in registered { object.isDeleted = false; object.changed = [] }
        catchUp()
        hasUnprocessed = true
        processPendingChanges()
    }

    func refreshAllObjects() { catchUp() }
    func mergeChanges(fromContextDidSave notification: Notification) { catchUp() }
    func refresh(_ object: NSManagedObject, mergeChanges: Bool) {
        if !mergeChanges { object.changed = [] }
        catchUp()
        hasUnprocessed = true
    }

    func fetch<T: NSManagedObject>(_ request: NSFetchRequest<T>) throws -> [T] {
        let found = matching(request)
        if !found.isEmpty { hasLoaded = true }
        if retainsRegisteredObjects { registeredObjects.formUnion(found) }
        return found
    }

    func count<T: NSManagedObject>(for request: NSFetchRequest<T>) throws -> Int { matching(request).count }

    private func matching<T: NSManagedObject>(_ request: NSFetchRequest<T>) -> [T] {
        catchUp()
        processPendingChanges()
        let found = registered.filter { !$0.isDeleted && $0.entity.name == request.entityName && request.predicate?.matches($0) ?? true }
        let sorted = found.enumerated().sorted { a, b in
            for descriptor in request.sortDescriptors ?? [] {
                let order = compare(a.element.values[descriptor.key], b.element.values[descriptor.key])
                if order != .orderedSame { return order == (descriptor.ascending ? .orderedAscending : .orderedDescending) }
            }
            return a.offset < b.offset
        }
        return sorted.dropFirst(request.fetchOffset).prefix(request.fetchLimit > 0 ? request.fetchLimit : .max).map { $0.element as! T }
    }

    func existingObject(with id: NSManagedObjectID) throws -> NSManagedObject {
        catchUp()
        guard let object = registered.first(where: { $0.objectID == id && !$0.isDeleted }) else { throw CocoaError(.fileNoSuchFile) }
        return object
    }

    /// Sums worked out by the store: one row from each, over what is saved.
    func fetch(_ request: NSFetchRequest<NSDictionary>) throws -> [NSDictionary] {
        guard request.resultType == .dictionaryResultType, let sums = request.propertiesToFetch as? [NSExpressionDescription] else { fatalError("can only model sums") }
        catchUp()
        let matching = Set(registered.filter { $0.entity.name == request.entityName && request.predicate?.matches($0) ?? true }.map(\.objectID))
        return persistentStoreCoordinator!.persistentStores.map { store in
            let rows = store.rows.filter { matching.contains($0.id) }
            return NSDictionary(dictionary: Dictionary(uniqueKeysWithValues: sums.map { sum in
                (sum.name, rows.reduce(0) { $0 + ($1.values[sum.expression!.keyPath] as! Double) })
            }))
        }
    }

    func performAndWait<T>(_ work: () throws -> T) rethrows -> T { try work() }
    func perform(_ work: @escaping () -> Void) { work() }
    func perform<T>(_ work: @escaping () throws -> T) async rethrows -> T { try work() }

    /// Takes in what other contexts have saved, except over changes made here.
    /// The app's view context does this by itself, a moment later.
    private func catchUp() {
        let rows = (persistentStoreCoordinator?.persistentStores ?? []).flatMap(\.rows)
        let known = Set(registered.map(\.objectID))
        for row in rows where !known.contains(row.id) {
            let object = row.id.entity.objectClass.init(entity: row.id.entity, insertInto: nil)
            object.objectID = row.id
            object.managedObjectContext = self
            registered.append(object)
        }
        let saved = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.values) })
        let objects = Dictionary(uniqueKeysWithValues: registered.map { ($0.objectID, $0) })
        for object in registered where !object.isInserted && object.changed.isEmpty {
            guard let row = saved[object.objectID] else { forget(object); continue }
            object.values = row.mapValues { value in
                guard let id = value as? NSManagedObjectID else { return value }
                guard let other = objects[id] else { fatalError("\(object.entity.name) outlived the \(id.entity.name) it belongs to") }
                return other
            }
        }
        let versions = (persistentStoreCoordinator?.persistentStores ?? []).map(\.version)
        guard versions != seen else { return }
        seen = versions
        hasUnprocessed = true
        processPendingChanges()
    }

    private func forget(_ object: NSManagedObject) {
        object.managedObjectContext = nil
        registered.removeAll { $0 === object }
    }
}

final class NSPersistentCloudKitContainer {
    let persistentStoreCoordinator = NSPersistentStoreCoordinator()
    private(set) lazy var viewContext = {
        let context = newBackgroundContext()
        context.automaticallyMergesChangesFromParent = true
        return context
    }()

    func newBackgroundContext() -> NSManagedObjectContext {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = persistentStoreCoordinator
        return context
    }
    func canUpdateRecord(forManagedObjectWith id: NSManagedObjectID) -> Bool { true }
    func fetchShares(matching ids: [NSManagedObjectID]) throws -> [NSManagedObjectID: CKShare] { [:] }
}

// MARK: Fetching

final class NSFetchRequest<Result> {
    let entityName: String
    var predicate: NSPredicate?
    var sortDescriptors: [NSSortDescriptor]?
    var fetchLimit = 0
    var fetchOffset = 0
    var propertiesToFetch: [Any]?
    var resultType = NSFetchRequestResultType.managedObjectResultType
    init(entityName: String) { self.entityName = entityName }
}

enum NSFetchRequestResultType { case managedObjectResultType, dictionaryResultType }

final class NSExpressionDescription: NSPropertyDescription { var expression: NSExpression?; var expressionResultType = NSAttributeType.doubleAttributeType }

/// "sum:" over one attribute.
final class NSExpression {
    let keyPath: String
    init(forKeyPath keyPath: String) { self.keyPath = keyPath }
    init(forFunction name: String, arguments: [NSExpression]) {
        guard name == "sum:", arguments.count == 1 else { fatalError("can't model \(name)") }
        keyPath = arguments[0].keyPath
    }
}

struct NSSortDescriptor { let key: String; let ascending: Bool }

/// "key == %@ AND other > 0": plain comparisons, all of which must hold.
class NSPredicate {
    fileprivate let matches: (NSManagedObject) -> Bool

    init(format: String, _ arguments: Any...) {
        var arguments = arguments[...]
        let tests = format.components(separatedBy: " AND ").map { clause -> (NSManagedObject) -> Bool in
            let words = clause.split(separator: " ").map(String.init)
            guard words.count == 3 else { fatalError("can't model the predicate \"\(clause)\"; run that test on a simulator") }
            let key = words[0] == "%K" ? arguments.removeFirst() as! String : words[0], comparison = words[1]
            var value: Any?
            switch words[2] {
            case "%@": value = arguments.removeFirst(); if let date = value as? NSDate { value = Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate) }
            case "nil": value = nil
            default: value = Double(words[2])!
            }
            return { object in
                let stored = object.values[key]
                switch comparison {
                case "==": return compare(stored, value) == .orderedSame
                case "==[c]": return (stored as? String)?.caseInsensitiveCompare(value as! String) == .orderedSame
                case "!=": return compare(stored, value) != .orderedSame
                case "CONTAINS[cd]": return (stored as? String)?.range(of: value as! String, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                case "IN": return (value as! [Any]).contains { compare(stored, $0) == .orderedSame }
                case "<": return stored != nil && compare(stored, value) == .orderedAscending
                case ">": return stored != nil && compare(stored, value) == .orderedDescending
                case ">=": return stored != nil && compare(stored, value) != .orderedAscending
                case "<=": return stored != nil && compare(stored, value) != .orderedDescending
                default: fatalError("can't model \(comparison)")
                }
            }
        }
        precondition(arguments.isEmpty, format)
        matches = { object in tests.allSatisfy { $0(object) } }
    }

    fileprivate init(_ matches: @escaping (NSManagedObject) -> Bool) { self.matches = matches }
}

final class NSCompoundPredicate: NSPredicate {
    init(andPredicateWithSubpredicates parts: [NSPredicate]) { super.init { object in parts.allSatisfy { $0.matches(object) } } }
    init(orPredicateWithSubpredicates parts: [NSPredicate]) { super.init { object in parts.contains { $0.matches(object) } } }
}

private func compare(_ a: Any?, _ b: Any?) -> ComparisonResult {
    func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult { a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame }
    switch (a, b) {
    case (nil, nil): return .orderedSame
    case (nil, _): return .orderedAscending
    case (_, nil): return .orderedDescending
    case let (a as Date, b as Date): return order(a, b)
    case let (a as Double, b as Double): return order(a, b)
    case let (a as String, b as String): return order(a, b)
    case let (a as UUID, b as UUID): return order(a.uuidString, b.uuidString)
    case let (a as NSManagedObject, b as NSManagedObject): return a === b ? .orderedSame : .orderedAscending
    default: fatalError("can't compare \(a!) with \(b!)")
    }
}
