import CoreData
import Foundation

/// Whole-log export and import as plain JSON. Entries carry their ids, so
/// importing the same file twice changes nothing, and a file from another
/// phone merges instead of duplicating.
enum Backup {
    struct Entry: Codable {
        var id: UUID
        var kind: String
        var startedAt: Date
        var endedAt: Date?
        var amountML: Double
        var side: String?
        var diaper: String?
        var note: String?
        var loggedBy: String?
        var weightGrams: Double
        var lengthCM: Double
        var headCM: Double
        var temperatureC: Double
        var label: String?
        /// The full JPEG, base64 in the JSON (`Data` encodes that way). The
        /// thumbnail is rebuilt on import when it is missing.
        var photo: Data?
        var photoThumb: Data?
    }

    struct File: Codable {
        var version = 2
        var app = "Mina"
        var exportedAt = Date.now
        /// Which log this came from; older files don't say.
        var babyID: UUID?
        var babyName: String
        var birthDate: Date?
        /// How many entries carry a picture and how many bytes those add,
        /// before base64: a file with photos is megabytes, not kilobytes.
        var photoCount = 0
        var photoBytes = 0
        var entries: [Entry]

        init(babyID: UUID?, babyName: String, birthDate: Date?, photoCount: Int, photoBytes: Int, entries: [Entry]) {
            self.babyID = babyID
            self.babyName = babyName
            self.birthDate = birthDate
            self.photoCount = photoCount
            self.photoBytes = photoBytes
            self.entries = entries
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            version = try values.decode(Int.self, forKey: .version)
            app = try values.decode(String.self, forKey: .app)
            exportedAt = try values.decode(Date.self, forKey: .exportedAt)
            babyID = try values.decodeIfPresent(UUID.self, forKey: .babyID)
            babyName = try values.decode(String.self, forKey: .babyName)
            birthDate = try values.decodeIfPresent(Date.self, forKey: .birthDate)
            photoCount = try values.decodeIfPresent(Int.self, forKey: .photoCount) ?? 0
            photoBytes = try values.decodeIfPresent(Int.self, forKey: .photoBytes) ?? 0
            entries = try values.decode([Entry].self, forKey: .entries)
        }

        /// False when the file is plainly this baby's. An older file without
        /// an id goes by the name and birthday.
        func needsConfirmation(for baby: Baby) -> Bool {
            if let babyID { return babyID != baby.id }
            guard babyName.localizedCaseInsensitiveCompare(baby.displayName) == .orderedSame else { return true }
            guard let birthDate, let target = baby.birthDate else { return false }
            return !Calendar.current.isDate(birthDate, inSameDayAs: target)
        }
    }

    static func makeFile(baby: Baby, in context: NSManagedObjectContext) throws -> File {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        let entries = try context.fetch(request).map { entry in
            Entry(id: entry.id ?? UUID(), kind: entry.kindRaw ?? entry.kind.rawValue, startedAt: entry.startedAt ?? .now, endedAt: entry.endedAt,
                  amountML: entry.amountML, side: entry.sideRaw, diaper: entry.diaperRaw, note: entry.note, loggedBy: entry.loggedBy,
                  weightGrams: entry.weightGrams, lengthCM: entry.lengthCM, headCM: entry.headCM, temperatureC: entry.temperatureC, label: entry.label,
                  photo: entry.photo, photoThumb: entry.photoThumb)
        }
        let photos = entries.compactMap(\.photo)
        return File(babyID: baby.id, babyName: baby.displayName, birthDate: baby.birthDate,
                    photoCount: photos.count, photoBytes: photos.reduce(0) { $0 + $1.count }, entries: entries)
    }

    static func exportData(baby: Baby, in context: NSManagedObjectContext) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(try makeFile(baby: baby, in: context))
    }

    static let csvBatchSize = 128

    static func csvRequest(for baby: Baby) -> NSFetchRequest<NSDictionary> {
        let request = NSFetchRequest<NSDictionary>(entityName: "LogEntry")
        request.predicate = NSPredicate(format: "baby == %@", baby)
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = ["id", "kindRaw", "startedAt", "endedAt", "amountML", "sideRaw", "diaperRaw",
                                     "label", "note", "loggedBy", "weightGrams", "lengthCM", "headCM", "temperatureC", "photoThumb"]
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false), NSSortDescriptor(key: "id", ascending: true)]
        request.fetchLimit = csvBatchSize
        return request
    }

    /// Project just the CSV columns and inline thumbnail, never the external JPEG.
    static func csvData(baby: Baby, in context: NSManagedObjectContext) throws -> Data {
        let request = csvRequest(for: baby)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let name = baby.displayName
        let birth = baby.birthDate.map { formatter.string(from: $0) } ?? ""
        var data = Data("baby,birth_date,id,kind,started_at,ended_at,amount_ml,side,diaper,label,note,logged_by,weight_g,length_cm,head_cm,temperature_c,has_photo\r\n".utf8)
        let total = LogEntry.request()
        total.predicate = request.predicate
        let count = try context.count(for: total)
        for offset in stride(from: 0, to: count, by: csvBatchSize) {
            request.fetchOffset = offset
            let batch = try context.fetch(request)
            for entry in batch {
                func text(_ key: String) -> String { entry[key] as? String ?? "" }
                func measurement(_ key: String) -> String { number(entry[key] as? Double ?? 0) }
                let id = entry["id"] as? UUID ?? UUID()
                let start = formatter.string(from: entry["startedAt"] as? Date ?? .now)
                let end = (entry["endedAt"] as? Date).map { formatter.string(from: $0) } ?? ""
                let row = [name, birth, id.uuidString, text("kindRaw"), start, end, measurement("amountML"),
                           text("sideRaw"), text("diaperRaw"), text("label"), text("note"), text("loggedBy"),
                           measurement("weightGrams"), measurement("lengthCM"), measurement("headCM"),
                           measurement("temperatureC"), entry["photoThumb"] is Data ? "true" : "false"]
                data.append(contentsOf: (row.map(csvCell).joined(separator: ",") + "\r\n").utf8)
            }
        }
        return data
    }

    private static func csvCell(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double) -> String {
        value == 0 ? "" : String(format: "%.6f", value).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    /// Adds entries whose ids aren't in the log yet. Returns how many were added.
    @discardableResult
    static func importData(_ data: Data, into baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        try restore(decode(data), into: baby, in: context)
    }

    /// Reads and checks a whole file without touching the log.
    static func decode(_ data: Data) throws -> File {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(File.self, from: data)
        // Leave headroom for unit conversions and totals. Stash withdrawals are signed.
        let limit = Double(Int32.max)
        for item in file.entries {
            let measurements = [item.weightGrams, item.lengthCM, item.headCM, item.temperatureC]
            guard measurements.allSatisfy({ (0...limit).contains($0) }),
                  item.amountML >= 0 || item.kind == EntryKind.stash.rawValue,
                  abs(item.amountML) <= limit else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return file
    }

    /// Adds the file's new entries in one save, or none of them.
    static func restore(_ file: File, into baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        let babyID = baby.objectID
        let added = try Logbook.isolatedWrite(in: context) { writer in
            guard let target = try writer.existingObject(with: babyID) as? Baby else { throw LogbookError.notSetUp }
            return try insert(file, into: target, in: writer)
        }
        if baby.birthDate == nil, file.birthDate != nil { context.refresh(baby, mergeChanges: true) }
        if added > 0 { Logbook.shared.didChangeEntries(for: baby, in: context) }
        return added
    }

    private static func insert(_ file: File, into baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        let ids = file.entries.map(\.id)
        let existing = LogEntry.request()
        existing.predicate = NSPredicate(format: "baby == %@ AND id IN %@", baby, ids)
        var known = Set(try context.fetch(existing).compactMap(\.id))
        var added = 0
        for item in file.entries where known.insert(item.id).inserted {
            // The model names "LogEntry" as this exact class, so the cast holds.
            let entry = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
            entry.id = item.id
            // V1 and V2 carry the caregiver's name, but no creation time or
            // device ID. Leave those unknown so Siri cannot undo a restore.
            entry.kindRaw = item.kind
            entry.startedAt = item.startedAt
            entry.endedAt = item.endedAt
            entry.amountML = item.amountML
            entry.sideRaw = item.side
            entry.diaperRaw = item.diaper
            entry.note = item.note
            entry.loggedBy = item.loggedBy
            entry.weightGrams = item.weightGrams
            entry.lengthCM = item.lengthCM
            entry.headCM = item.headCM
            entry.temperatureC = item.temperatureC
            entry.label = item.label
            if let photo = item.photo {
                entry.photo = photo
                entry.photoThumb = item.photoThumb ?? PhotoStore.prepare(data: photo)?.thumb
            }
            entry.baby = baby
            if let store = baby.objectID.persistentStore { context.assign(entry, to: store) }
            added += 1
        }
        if baby.birthDate == nil { baby.birthDate = file.birthDate }
        return added
    }

    /// Where a recovery build drops its export so it can be copied off the phone.
    static var autoExportURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("mina-export.json")
    }
}
