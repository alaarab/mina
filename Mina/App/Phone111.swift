#if DEBUG
import CoreData
import Foundation

/// A phone as 1.1.1 leaves it, with its settings under its own keys and its log in
/// its own two files: for `-fresh-install -update-from-1.1.1`, and for tests.
/// An update happens once on each phone, to a real log, and nothing in a file
/// written here a moment ago tells how it goes.
///
/// 1.1.1 can't run beside this version. What stands in for it is a copy of its
/// model (4fbace4) and entries with the columns it filled; `Phone111Tests` holds
/// both the columns and the keys against what its own sources wrote. Not its own
/// are the file format, which is this iOS's, and what iCloud keeps beside the log.
///
/// Don't bring any of it up to date.
struct Phone111 {
    static var isWanted: Bool { ProcessInfo.processInfo.arguments.contains("-update-from-1.1.1") }

    /// The parent who was invited: her log is in the file for shared ones, beside one
    /// they had begun themselves and said "Keep both" about.
    var isInvited = false
    /// How far back the log goes. 310 days are 5,000 entries.
    var days = 6
    /// On the minute.
    let now: Date
    let baby = UUID(), own = UUID()
    /// This one is Kim's.
    let phone = UUID().uuidString, sams = UUID().uuidString

    init(isInvited: Bool = false, days: Int = 6, now: Date = .now) {
        (self.isInvited, self.days) = (isInvited, days)
        self.now = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    fileprivate func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    // MARK: The log

    /// Its columns by name, for one entry.
    typealias Row = [String: Any]

    fileprivate func row(_ kind: String, _ minutes: Double, by name: String = "Kim", for length: Double? = nil, _ more: Row = [:]) -> Row {
        var row: Row = ["id": UUID(), "kindRaw": kind, "startedAt": ago(minutes), "createdAt": ago(minutes).addingTimeInterval(30),
                        "loggedBy": name, "deviceID": name == "Kim" ? phone : sams]
        if let length { row["endedAt"] = ago(minutes - length) }
        return row.merging(more) { $1 }
    }

    private static let ounce = 29.5735

    /// A week or more, up to a nap that is going on. Seen between 14:00 and 15:00, what is
    /// less than 14 hours ago is of the same day.
    func entries(photo: (full: Data, thumb: Data)? = nil) -> [Row] {
        func ounces(_ number: Double) -> Row { ["amountML": number * Self.ounce] }
        var rows = [
            row("bottle", 780, by: "Sam", ounces(4)),
            row("nursing", 570, for: 15, ["sideRaw": "both", "label": "left 9m · right 6m"]),
            row("diaper", 480, ["diaperRaw": "wet"]),
            row("sleep", 450, for: 90),
            row("bottle", 390, by: "Sam", ounces(4)),
            row("medicine", 380, ["label": "Vitamin D · 400 IU"]),
            row("diaper", 300, by: "Sam", ["diaperRaw": "both"]),
            row("nursing", 240, for: 12, ["sideRaw": "right", "label": "right 12m"]),
            // Both changed it, or both wrote it down.
            row("diaper", 122, by: "Sam", ["diaperRaw": "wet"]),
            row("diaper", 120, ["diaperRaw": "wet"]),
            row("bottle", 60, ounces(3.5)),
            row("sleep", 35),
            // The day before, and this as well.
            row("bottle", 1293, by: "Sam", ounces(4)),
            row("growth", 3 * 1440, ["weightGrams": 5200.0, "lengthCM": 57.5]),
        ]
        for minutes in stride(from: 930.0, through: Double(days) * 1440, by: 180) { rows.append(row("bottle", minutes, ounces(4))) }
        for minutes in stride(from: 1080.0, through: Double(days) * 1440, by: 360) {
            rows += [row("sleep", minutes, for: 100), row("diaper", minutes - 110, ["diaperRaw": "wet"])]
        }
        var note: Row = ["note": "Laughed at the dog"]
        if let photo { note.merge(["photo": photo.full, "photoThumb": photo.thumb]) { $1 } }
        // Once more every ten days, in a log that goes back that far.
        for minutes in stride(from: 200.0, through: Double(days) * 1440, by: 10 * 1440) { rows.append(row("note", minutes, note)) }
        return rows
    }

    /// Its `shiftsJSON`. Sam is on from 9 PM to 2 AM, then Kim until 7.
    var shifts: String {
        let blocks = [("Sam", sams, 1260, 120), ("Kim", phone, 120, 420)].map { name, phone, start, end in
            #"{"id":"\#(UUID().uuidString)","endMinute":\#(end),"deviceID":"\#(phone)","name":"\#(name)","startMinute":\#(start)}"#
        }
        return "[\(blocks.joined(separator: ","))]"
    }

    // MARK: The settings

    /// All six goals, as its Settings saved them the moment "Set my own goals" went on.
    static let goals = ["feeds": 9, "volume": 24 * ounce, "wet": 7, "dirty": 2, "sleep": 15.5, "feedGap": 3.5]

    /// What isn't among them was never touched, and 1.1.1 stored nothing then: not the
    /// units, nor the sleep timer on the Lock Screen. `current` is this version, which
    /// 1.1.1 can't be the one before of while the project still says 1.1.1.
    func settings(current: String = "") -> [String: Any] {
        ["deviceID": phone,
         "yourName": "Kim",
         "lastBottleML": 3.5 * Self.ounce,
         "lastNursingSide": "right",
         "goals.custom": (try? JSONEncoder().encode(Self.goals)) ?? Data(),
         "feedAlarmOn": true,
         "feedAlarmGapMinutes": 150,
         "feedAlarmArmedForFeed": ago(60),
         "feedAlarmID": UUID().uuidString,
         "weeklyDigestOn": false,
         "partner.cloudSubscription.v1": true,
         // Turned on once, and off again.
         "liveActivity.nursing.enabled": false,
         "liveActivity.nursing.enabled.since": ago(20 * 1440),
         "merge.declined.\(own.uuidString)": true,
         "whatsNew.seenVersion": current == "1.1.1" ? "1.1.0" : "1.1.1"]
    }
}

// MARK: The update

/// Puts that phone in place, opens its files as 1.1.1 did, and watches what the first
/// launch does with them.
enum UpdateFrom111 {
    struct Taken: Error {}

    /// Only on a phone with nothing on it: no file of a log in `folder`, and no phone
    /// that `defaults` are the settings of.
    static func put(_ phone: Phone111, in folder: URL, defaults: UserDefaults, current: String = "", photo: (full: Data, thumb: Data)? = nil) throws {
        let files = ["Mina.sqlite", "Mina-shared.sqlite"].map { folder.appendingPathComponent($0) }
        guard !files.contains(where: { FileManager.default.fileExists(atPath: $0.path) }), defaults.object(forKey: "deviceID") == nil else { throw Taken() }
        try open(files) { context, stores in
            func insert(_ entity: String, _ row: Phone111.Row, into store: NSPersistentStore) -> NSManagedObject {
                let object = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
                context.assign(object, to: store)
                for (column, value) in row { object.setValue(value, forKey: column) }
                return object
            }
            let born = Calendar.current.startOfDay(for: phone.ago(Double(max(70, phone.days + 2)) * 1440)), store = stores[phone.isInvited ? 1 : 0]
            let ada = insert("Baby", ["id": phone.baby, "name": "Ada", "birthDate": born, "shiftsJSON": phone.shifts], into: store)
            for row in phone.entries(photo: photo) { insert("LogEntry", row, into: store).setValue(ada, forKey: "baby") }
            if phone.isInvited {
                let theirs = insert("Baby", ["id": phone.own, "name": "Ada", "birthDate": born], into: stores[0])
                insert("LogEntry", phone.row("bottle", 9 * 1440, ["amountML": 60.0]), into: stores[0]).setValue(theirs, forKey: "baby")
            }
            try context.save()
        }
        for (key, value) in phone.settings(current: current) { defaults.set(value, forKey: key) }
    }

    /// The files as 1.1.1 opened them, but without iCloud, and closed again after `work`.
    static func open(_ files: [URL], _ work: (NSManagedObjectContext, [NSPersistentStore]) throws -> Void) throws {
        let container = NSPersistentCloudKitContainer(name: "Mina", managedObjectModel: Phone111.model)
        container.persistentStoreDescriptions = files.map { file in
            let description = NSPersistentStoreDescription(url: file)
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
            description.setOption(FileProtectionType.completeUntilFirstUserAuthentication.rawValue as NSString, forKey: NSPersistentStoreFileProtectionKey)
            return description
        }
        var failure: Error?
        container.loadPersistentStores { _, error in failure = failure ?? error }
        let coordinator = container.persistentStoreCoordinator
        defer {
            container.viewContext.reset()
            for store in coordinator.persistentStores { try? coordinator.remove(store) }
        }
        if let failure { throw failure }
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.transactionAuthor = "mina"
        try work(container.viewContext, files.compactMap { coordinator.persistentStore(for: $0) })
    }

    /// Says in the console what this version saves into the log and into the settings
    /// before anybody has tapped anything. What goes into the log goes to the other phone too.
    static func watch(_ defaults: UserDefaults, suite: String, for seconds: TimeInterval = 15) {
        NotificationCenter.default.addObserver(forName: .NSManagedObjectContextWillSave, object: nil, queue: nil) { note in
            guard let context = note.object as? NSManagedObjectContext else { return }
            let changed = context.updatedObjects.map { "\($0.entity.name ?? "") \($0.changedValues().keys.sorted())" }
            NSLog("update: saves \(context.insertedObjects.count) new, \(context.deletedObjects.count) deleted, changed \(changed)")
        }
        let before = defaults.persistentDomain(forName: suite) ?? [:]
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            let after = defaults.persistentDomain(forName: suite) ?? [:]
            let new = after.filter { ($0.value as? NSObject)?.isEqual(before[$0.key]) != true }.map { "\($0.key)=\($0.value)" }
            NSLog("update: settings new or changed: \(new.sorted()); gone: \(before.keys.filter { after[$0] == nil }.sorted())")
        }
    }
}

// MARK: Its model

extension Phone111 {
    /// `MinaModel.model` of 1.1.1, but for the two class names: with them there would
    /// be two entities for `Baby` in one process, and Core Data couldn't tell which one
    /// is meant. They, and the default values, are no part of what makes two models
    /// the same.
    static let model: NSManagedObjectModel = {
        let baby = NSEntityDescription()
        baby.name = "Baby"
        baby.managedObjectClassName = "NSManagedObject"

        let entry = NSEntityDescription()
        entry.name = "LogEntry"
        entry.managedObjectClassName = "NSManagedObject"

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
#endif
