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
        /// When it was logged, which is what Siri's "undo" goes by. Files
        /// from 1.1.1 and earlier don't have it.
        var createdAt: Date?
    }

    struct File: Codable {
        var version = 2
        var app = "Mina"
        var exportedAt = Date.now
        var babyName: String
        var birthDate: Date?
        /// How many entries carry a picture and how many bytes those add,
        /// before base64: a file with photos is megabytes, not kilobytes.
        var photoCount = 0
        var photoBytes = 0
        var entries: [Entry]
    }

    enum ImportError: LocalizedError {
        case notABackup
        case otherBaby(name: String)

        var errorDescription: String? {
            switch self {
            case .notABackup: return "That isn't a complete Mina backup. Export it again, or download the whole file first."
            case .otherBaby(let name): return "That is \(name)'s backup. Choose \(name) under Settings → Baby first, then import it."
            }
        }
    }

    /// Without `pictures`, an entry that has one gets empty data in its place.
    static func makeFile(baby: Baby, in context: NSManagedObjectContext, pictures: Bool = true) throws -> File {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        let entries = try context.fetch(request).map { Entry($0, pictures: pictures) }
        let photos = entries.compactMap(\.photo)
        return File(babyName: baby.displayName, birthDate: baby.birthDate,
                    photoCount: photos.count, photoBytes: photos.reduce(0) { $0 + $1.count }, entries: entries)
    }

    static func exportData(baby: Baby, in context: NSManagedObjectContext) throws -> Data {
        var data = Data()
        try export(baby: baby, in: context) { data.append($0) }
        return data
    }

    /// The same file, straight onto the disk. Returns how many bytes it is.
    @discardableResult
    static func export(baby: Baby, in context: NSManagedObjectContext, to url: URL) throws -> Int {
        let part = url.appendingPathExtension("part")
        defer { try? FileManager.default.removeItem(at: part) }
        guard FileManager.default.createFile(atPath: part.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        var size = 0
        try export(baby: baby, in: context) { piece in
            try handle.write(contentsOf: piece)
            size += piece.count
        }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: part, to: url)
        return size
    }

    /// Hands the file over entry by entry, with one picture in memory at a time.
    /// Made in one go it takes four times what the pictures do, and with two
    /// years of them iOS can end Mina before there is a file.
    static func export(baby: Baby, in context: NSManagedObjectContext, write: (Data) throws -> Void) throws {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        let entries = try context.fetch(request)
        var file = File(babyName: baby.displayName, birthDate: baby.birthDate, entries: [])
        let encoder = encoder(as: [.prettyPrinted, .sortedKeys])
        /// What comes before the entries and after them. Her name can't be taken
        /// for the key: a quote inside it has a backslash.
        func frame() throws -> (before: Data, after: Data) {
            let data = try encoder.encode(file)
            guard let key = data.range(of: Data("\"entries\"".utf8)),
                  let open = data.range(of: Data("[".utf8), in: key.upperBound..<data.endIndex),
                  let close = data.range(of: Data("]".utf8), in: open.upperBound..<data.endIndex) else { throw CocoaError(.coderInvalidValue) }
            return (data[..<open.upperBound], data[close.lowerBound...])
        }
        try write(try frame().before)
        for (index, entry) in entries.enumerated() {
            try autoreleasepool {
                let item = Entry(entry, pictures: true)
                try write(Data((index == 0 ? "\n" : ",\n").utf8) + (try encoder.encode(item)))
                guard let photo = item.photo else { return }
                file.photoCount += 1
                file.photoBytes += photo.count
                if !entry.hasChanges { context.refresh(entry, mergeChanges: false) }   // lets go of it
            }
        }
        try write(Data("\n".utf8) + (try frame().after))
    }

    static func encode(_ file: File, as format: JSONEncoder.OutputFormatting) throws -> Data {
        try encoder(as: format).encode(file)
    }

    private static func encoder(as format: JSONEncoder.OutputFormatting) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = format
        return encoder
    }

    static func decode(_ data: Data) throws -> File {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(File.self, from: data) else { throw ImportError.notABackup }
        return file
    }

    /// Spreadsheet-friendly export. Photos stay in the JSON backup; CSV marks
    /// their presence without turning each image into megabytes of base64.
    /// Times are the phone's own, with the offset: in UTC an 11 PM feed was on
    /// the next day, and a birthday east of London on the day before.
    static func csvData(baby: Baby, in context: NSManagedObjectContext, timeZone: TimeZone = .current) throws -> Data {
        let file = try makeFile(baby: baby, in: context, pictures: false)
        let formatter = ISO8601DateFormatter(), day = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = timeZone
        day.formatOptions = .withFullDate
        day.timeZone = timeZone
        var rows = [["baby", "birth_date", "id", "kind", "started_at", "ended_at", "amount_ml", "side", "diaper", "label", "note", "logged_by", "weight_g", "length_cm", "head_cm", "temperature_c", "has_photo"]]
        rows += file.entries.map { entry in
            [typed(file.babyName), file.birthDate.map { day.string(from: $0) } ?? "", entry.id.uuidString, entry.kind,
             formatter.string(from: entry.startedAt), entry.endedAt.map { formatter.string(from: $0) } ?? "", number(entry.amountML),
             entry.side ?? "", entry.diaper ?? "", typed(label(of: entry)), typed(entry.note ?? ""), typed(entry.loggedBy ?? ""),
             number(entry.weightGrams), number(entry.lengthCM), number(entry.headCM), number(entry.temperatureC), entry.photo == nil ? "false" : "true"]
        }
        let text = rows.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    /// Solids keep food and allergens in one field, split by a control character.
    private static func label(of entry: Entry) -> String {
        guard entry.kind == EntryKind.solid.rawValue else { return entry.label ?? "" }
        let solid = SolidMetadata.decode(entry.label)
        return solid.allergens.isEmpty ? solid.food : "\(solid.food) (allergens: \(solid.allergens.joined(separator: ", ")))"
    }

    /// Text somebody typed. A spreadsheet runs a cell that starts like a formula:
    /// the note "- fussy" shows as #NAME?, and a pasted one can fetch a web page.
    /// The apostrophe makes it plain text.
    private static func typed(_ value: String) -> String {
        guard let first = value.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) else { return value }
        return "'" + value
    }

    private static func csvCell(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double) -> String {
        value == 0 ? "" : String(format: "%.6f", value).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    /// Adds entries whose ids aren't in the log yet. Returns how many were added.
    /// Refuses a file that belongs to another baby on this phone: two logs run
    /// together can't be told apart again.
    @discardableResult
    static func importData(_ data: Data, into baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        try add(try decode(data), to: baby, in: context)
    }

    /// Part of a file is in the log, saved and whole. Doing it again adds the rest.
    struct Stopped: Error {
        let added: Int
        let cause: Error
    }

    @discardableResult
    static func add(_ file: File, to baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        try Logbook.shared.requireLog(baby, in: context)
        try Logbook.shared.requireWriteAccess(to: baby)
        func isNamed(_ candidate: Baby) -> Bool { candidate.displayName.caseInsensitiveCompare(file.babyName) == .orderedSame }
        if !isNamed(baby), try context.fetch(Baby.request()).contains(where: isNamed) { throw ImportError.otherBaby(name: file.babyName) }
        var known = try Logbook.shared.entryIDs(for: baby, in: context)
        var added: [LogEntry] = []
        for item in file.entries where known.insert(item.id).inserted {
            // The model names "LogEntry" as this exact class, so the cast holds.
            let entry = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
            entry.id = item.id
            // Not now: the whole file would be this phone's newest entries,
            // and "undo the last entry" would delete one of them.
            entry.createdAt = item.createdAt ?? item.startedAt
            // A file doesn't say which phone it was. The partner's entries must
            // not make this one the partner's: shifts ring the phone that logs
            // under a name.
            let by = item.loggedBy ?? ""
            entry.deviceID = by.isEmpty || Shifts.isMyName(by) ? Prefs.deviceID : nil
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
            // Nursing without a side log is over; see `Logbook.add`.
            if entry.isOngoingNursing, (item.label ?? "").isEmpty { entry.endedAt = entry.startedAt }
            if let photo = item.photo, !photo.isEmpty {
                entry.photo = photo
                entry.photoThumb = item.photoThumb ?? PhotoStore.prepare(data: photo)?.thumb
            }
            entry.baby = baby
            if let store = baby.objectID.persistentStore { context.assign(entry, to: store) }
            added.append(entry)
        }
        // A timer in the file was going when the file was made, not now. That is
        // as long as anyone can say it went on, or until the next one started.
        let open = added.filter { $0.isOngoingSleep || $0.isOngoingNursing }
        let ends = open.map { $0.openTimer(now: max(file.exportedAt, $0.startedAt ?? file.exportedAt))?.end ?? file.exportedAt }
        for (timer, end) in zip(open, ends) {
            if timer.kind == .nursing { Logbook.shared.finishNursing(timer, at: end) } else { timer.endedAt = end }
        }
        var learnedBirthDate = false
        if baby.birthDate == nil, let birthDate = file.birthDate { baby.birthDate = birthDate; learnedBirthDate = true }
        if !added.isEmpty || learnedBirthDate { try Logbook.commit(context) }
        // One pass of the after-save hooks for the whole file, not one per entry.
        if !added.isEmpty { Logbook.shared.didChangeEntries(for: baby, in: context) }
        return added.count
    }

    /// Where a recovery build drops its export so it can be copied off the phone.
    static var autoExportURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("mina-export.json")
    }
}

// Written out so a file only needs what every version has written. Backups made
// before photos (1.0.0) have no photo counts, and couldn't be imported.
extension Backup.File {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
        app = try values.decodeIfPresent(String.self, forKey: .app) ?? "Mina"
        exportedAt = try values.decodeIfPresent(Date.self, forKey: .exportedAt) ?? .now
        babyName = try values.decode(String.self, forKey: .babyName)
        birthDate = try values.decodeIfPresent(Date.self, forKey: .birthDate)
        photoCount = try values.decodeIfPresent(Int.self, forKey: .photoCount) ?? 0
        photoBytes = try values.decodeIfPresent(Int.self, forKey: .photoBytes) ?? 0
        entries = try values.decode([Backup.Entry].self, forKey: .entries)
    }
}

private extension Backup.Entry {
    init(_ entry: LogEntry, pictures: Bool) {
        // The kind as stored: one this version doesn't know would become a note.
        self.init(id: entry.id ?? UUID(), kind: entry.kindRaw ?? EntryKind.note.rawValue, startedAt: entry.startedAt ?? .now, endedAt: entry.endedAt,
                  amountML: entry.amountML, side: entry.sideRaw, diaper: entry.diaperRaw, note: entry.note, loggedBy: entry.loggedBy,
                  weightGrams: entry.weightGrams, lengthCM: entry.lengthCM, headCM: entry.headCM, temperatureC: entry.temperatureC, label: entry.label,
                  photo: pictures ? entry.photo : entry.hasPhoto ? Data() : nil, photoThumb: pictures ? entry.photoThumb : nil, createdAt: entry.createdAt)
    }
}
