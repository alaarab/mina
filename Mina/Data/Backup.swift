import CoreData
import Foundation

/// Whole-log export and import as plain JSON. Entries carry their ids, so
/// importing the same file twice changes nothing, and a file from another
/// phone merges instead of duplicating.
enum Backup {
    struct Entry: Codable, Hashable {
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
        /// Which picture beside an automatic copy belongs to this entry.
        /// Older copies only say whether there was one.
        var photoVersion: String?
        /// When it was logged. Files from 1.1.1 and earlier don't have it.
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
        /// Who is on when, if there is a schedule. 1.1.1 has no such key, and
        /// neither reads this one nor misses it. See `ShiftsFromBackup`.
        var shifts: [ShiftBlock]?
        var differences = 0   // Result of comparing an automatic copy, never encoded.
        /// Set by `read`, whose entries have empty data in place of a picture:
        /// takes the one at this index from the file again, with its pictures.
        var whole: (@Sendable (Int) throws -> Entry)?

        private enum CodingKeys: String, CodingKey { case version, app, exportedAt, babyName, birthDate, photoCount, photoBytes, entries, shifts }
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

    static func photoVersion(_ thumb: Data) -> String {
        // FNV-1a, because `hashValue` is different at every launch.
        let hash = thumb.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }

    struct ConflictingEntries: LocalizedError {
        var inBackup = false

        var errorDescription: String? {
            if inBackup { return "This backup contains two different versions of the same entry. Try another backup." }
            return "Two copies of an entry differ, so please check the marked entries in History."
        }
    }

    static func entries(for baby: Baby, in context: NSManagedObjectContext, beforeRemoval: Bool) throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        let entries = try context.fetch(request)
        if beforeRemoval {
            var seen = [UUID: LogEntry]()
            for entry in entries {
                guard let id = entry.id, let first = seen.updateValue(entry, forKey: id) else { continue }
                guard Entry(first, pictures: true) == Entry(entry, pictures: true) else { throw ConflictingEntries() }
            }
        }
        return entries
    }

    /// Without `pictures`, an entry that has one gets empty data and its version.
    static func makeFile(baby: Baby, in context: NSManagedObjectContext, pictures: Bool = true, beforeRemoval: Bool = false) throws -> File {
        let entries = try entries(for: baby, in: context, beforeRemoval: beforeRemoval).map { entry in
            var item = Entry(entry, pictures: pictures)
            if beforeRemoval, !pictures, let thumb = entry.photoThumb {
                if entry.photo == nil { (item.photo, item.photoThumb) = (nil, thumb) }
                if !entry.hasChanges { context.refresh(entry, mergeChanges: false) }
            }
            return item
        }
        let photos = entries.compactMap(\.photo)
        return File(babyName: baby.displayName, birthDate: baby.birthDate,
                    photoCount: photos.count, photoBytes: photos.reduce(0) { $0 + $1.count }, entries: entries, shifts: shifts(of: baby))
    }

    private static func shifts(of baby: Baby) -> [ShiftBlock]? {
        let blocks = Shifts.blocks(for: baby)
        return blocks.isEmpty ? nil : blocks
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
        var file = File(babyName: baby.displayName, birthDate: baby.birthDate, entries: [], shifts: shifts(of: baby))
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

    /// All of it at once, for the copies Mina makes by itself: those have their
    /// pictures beside them. A file a parent picks goes through `read`.
    static func decode(_ data: Data) throws -> File { try decode(File.self, from: data) }

    private static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let value = try? decoder.decode(type, from: data) else { throw ImportError.notABackup }
        return value
    }

    // MARK: Reading a file that may not fit in memory

    /// The same as `decode`, and refuses the same files, with one picture in
    /// memory at a time. Every entry is checked here, before any goes in the log.
    static func read(_ url: URL) throws -> File {
        let handle = try FileHandle(forReadingFrom: url)
        return try read(size: Int(try handle.seekToEnd())) { range in
            try handle.seek(toOffset: UInt64(range.lowerBound))
            return try handle.read(upToCount: range.count) ?? Data()
        }
    }

    static func read(size: Int, bytes: @escaping @Sendable (Range<Int>) throws -> Data) throws -> File {
        let places = try findEntries(size: size, bytes: bytes)
        guard let first = places.first, let last = places.last else { return try decode(try bytes(0..<size)) }
        // Everything but the entries, with a 0 for each: is it one list of just
        // those, in a file that goes on to its end?
        struct Outline: Decodable { let entries: [Int] }
        var outline = Data(), end = 0
        for place in places {
            outline += try bytes(end..<place.lowerBound) + Data("0".utf8)
            end = place.upperBound
        }
        outline += try bytes(end..<size)
        guard try decode(Outline.self, from: outline).entries == places.map({ _ in 0 }) else { throw ImportError.notABackup }

        var file = try decode(try bytes(0..<first.lowerBound) + (try bytes(last.upperBound..<size)))
        let whole: @Sendable (Int) throws -> Entry = { try decode(Entry.self, from: try bytes(places[$0])) }
        file.entries = try places.indices.map { index in
            try autoreleasepool {
                var entry = try whole(index)
                if entry.photo != nil { (entry.photo, entry.photoThumb) = (Data(), nil) }
                return entry
            }
        }
        file.whole = whole
        return file
    }

    /// Where each entry is. This only counts the brackets outside of text, a
    /// megabyte at a time; whether they make sense is for `JSONDecoder` to say.
    private static func findEntries(size: Int, bytes: (Range<Int>) throws -> Data) throws -> [Range<Int>] {
        var entries: [Range<Int>] = [], entryStart = 0
        var depth = 0, isText = false, isEscaped = false, isList = false, key: [UInt8] = []
        let piece = 1 << 20, name = Array("entries".utf8)
        for start in stride(from: 0, to: size, by: piece) {
            try autoreleasepool {
                try bytes(start..<min(size, start + piece)).withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
                    for index in 0..<buffer.count {
                        switch buffer[index] {
                        case _ where isEscaped: isEscaped = false
                        case UInt8(ascii: "\\") where isText: isEscaped = true
                        case UInt8(ascii: "\""):
                            isText.toggle()
                            if isText, depth == 1 { key = [] }
                        case let letter where isText:
                            if depth == 1, key.count <= name.count { key.append(letter) }
                        case UInt8(ascii: "{"), UInt8(ascii: "["):
                            if depth == 1 { isList = key == name }
                            if depth == 2 { entryStart = start + index }
                            depth += 1
                        case UInt8(ascii: "}"), UInt8(ascii: "]"):
                            depth -= 1
                            if depth == 2, isList { entries.append(entryStart..<start + index + 1) }
                        default: break
                        }
                    }
                }
            }
        }
        return entries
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
             entry.side ?? "", diaper(of: entry), typed(label(of: entry)), typed(entry.note ?? ""), typed(entry.loggedBy ?? ""),
             number(entry.weightGrams), number(entry.lengthCM), number(entry.headCM), number(entry.temperatureC), entry.photo == nil ? "false" : "true"]
        }
        let text = rows.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    /// One that doesn't say, from a shortcut or an older phone, is wet in History and in every count. Only the
    /// spreadsheet says so too: the backup keeps what was written.
    private static func diaper(of entry: Entry) -> String {
        guard entry.kind == EntryKind.diaper.rawValue else { return entry.diaper ?? "" }
        return (entry.diaper.flatMap(DiaperKind.init(rawValue:)) ?? .wet).rawValue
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

    private static func checkDuplicates(_ file: File) throws {
        var seen = [UUID: Int]()
        for (index, entry) in file.entries.enumerated() {
            guard let previous = seen.updateValue(index, forKey: entry.id) else { continue }
            try autoreleasepool {
                guard file.entries[previous] == entry else { throw ConflictingEntries(inBackup: true) }
                // The streaming reader replaces each photo with empty data.
                if entry.photo != nil, let whole = file.whole, try whole(previous) != whole(index) {
                    throw ConflictingEntries(inBackup: true)
                }
            }
        }
    }

    /// Creation and export times don't tell us which edit came last.
    static func differences(_ file: File, from baby: Baby, in context: NSManagedObjectContext, automatic: Bool = false) throws -> Int {
        // ISO 8601 files omit fractional seconds. Thumbnails can be rebuilt.
        func comparable(_ entry: Entry) -> Entry {
            var copy = entry
            copy.startedAt = Date(timeIntervalSince1970: floor(entry.startedAt.timeIntervalSince1970))
            copy.endedAt = entry.endedAt.map { Date(timeIntervalSince1970: floor($0.timeIntervalSince1970)) }
            copy.createdAt = nil
            if copy.photo != nil { copy.photoThumb = nil }
            return copy
        }
        try checkDuplicates(file)
        let rows = try entries(for: baby, in: context, beforeRemoval: false)
        let byID = Dictionary(grouping: rows, by: \.id)
        var changed = Set<UUID>()
        for (index, item) in file.entries.enumerated() {
            guard let matches = byID[item.id], !changed.contains(item.id) else { continue }
            try autoreleasepool {
                var incoming = item
                if item.photo != nil, let whole = file.whole { incoming = try whole(index) }
                let saved = comparable(incoming)
                for row in matches {
                    defer { if !automatic && !row.hasChanges && row.hasPhoto { context.refresh(row, mergeChanges: false) } }
                    var current = comparable(Entry(row, pictures: !automatic))
                    if saved.photoVersion == nil { current.photoVersion = nil }
                    if saved != current { changed.insert(item.id); break }
                }
            }
        }
        return changed.count
    }

    static func differenceText(_ count: Int) -> String {
        guard count > 0 else { return "" }
        return Format.count(count, "entry differs", "entries differ") + (count == 1 ? ". Kept the version in the log." : ". Kept the versions in the log.")
    }

    static func importMessage(_ file: File, into baby: Baby, in context: NSManagedObjectContext) throws -> String {
        let changed = try differences(file, from: baby, in: context)
        let added = try add(file, to: baby, in: context)
        if added == 0 { return changed == 0 ? "Nothing new in that file." : differenceText(changed) }
        return "Imported \(Format.count(added, "entry", "entries"))." + (changed == 0 ? "" : " " + differenceText(changed))
    }

    /// Adds entries whose ids aren't in the log yet. Returns how many were added.
    /// Refuses a file that belongs to another baby on this phone: two logs run
    /// together can't be told apart again.
    @discardableResult
    static func importData(_ data: Data, into baby: Baby, in context: NSManagedObjectContext) throws -> Int {
        try add(try read(size: data.count) { data.subdata(in: data.startIndex + $0.lowerBound..<data.startIndex + $0.upperBound) }, to: baby, in: context)
    }

    /// Part of a file is in the log, saved and whole. Doing it again adds the rest.
    struct Stopped: LocalizedError {
        let added: Int
        let cause: Error

        var errorDescription: String? {
            "\(Format.count(added, "entry is", "entries are")) in the log, then it stopped. Import the same file again to add the rest. \(cause.localizedDescription)"
        }
    }

    private static let awake = BackgroundTime("Importing a backup")
    static var isBusy: Bool { awake.isHeld }

    /// Saved each time the pictures come to `step` bytes, so they needn't all be
    /// in memory. Each part is whole: what is in the log already is left out, and
    /// after one that failed the same file adds only the rest.
    @discardableResult
    static func add(_ file: File, to baby: Baby, in context: NSManagedObjectContext, step: Int = 10_000_000,
                    freeSpace: () -> Int = { let backups = AutoBackup(); return backups.freeSpace(backups.root) }) throws -> Int {
        try Logbook.shared.requireLog(baby, in: context)
        try Logbook.shared.requireWriteAccess(to: baby)
        func isNamed(_ candidate: Baby) -> Bool { candidate.displayName.caseInsensitiveCompare(file.babyName) == .orderedSame }
        if !isNamed(baby), try context.fetch(Baby.request()).contains(where: isNamed) { throw ImportError.otherBaby(name: file.babyName) }
        try checkDuplicates(file)
        var known = try Logbook.shared.entryIDs(for: baby, in: context)
        // Into a log that goes on, only what is missing: its shifts are what her parents made of them since.
        let isNew = known.isEmpty
        // Newest first: a timer is over by the time the next one starts, so that
        // one has to be in the log before it.
        var rest = file.entries.indices.filter { known.insert(file.entries[$0].id).inserted }.sorted {
            let (one, other) = (file.entries[$0], file.entries[$1])
            return (one.startedAt, one.endedAt == nil ? 0 : 1) > (other.startedAt, other.endedAt == nil ? 0 : 1)
        }[...]
        // Suspended with the log's file in use, Mina would be ended halfway.
        awake.begin()
        awake.claim()
        defer { awake.end() }
        var count = 0
        // One pass of the after-save hooks for the whole file, not one per entry.
        defer {
            if count > 0 {
                Logbook.shared.didChangeEntries(for: baby, in: context)
                if isNew { ShiftsFromBackup.keep(file.shifts, for: baby) }
            }
        }
        do {
            repeat {
                try autoreleasepool {
                    if count > 0 {
                        // The partner can stop sharing in between.
                        try Logbook.shared.requireLog(baby, in: context)
                        // Filled to the last byte, the phone couldn't save the next feed.
                        if freeSpace() - AutoBackup.roomForTheLog < step { throw CocoaError(.fileWriteOutOfSpace) }
                    }
                    count += try addPart(of: file, &rest, to: baby, in: context, step: step)
                    context.refreshAllObjects()   // lets go of the pictures
                }
            } while !rest.isEmpty
        } catch {
            context.rollback()
            throw count > 0 ? Stopped(added: count, cause: error) : error
        }
        return count
    }

    private static func addPart(of file: File, _ rest: inout ArraySlice<Int>, to baby: Baby, in context: NSManagedObjectContext, step: Int) throws -> Int {
        var added: [LogEntry] = [], bytes = 0
        while bytes < step, let index = rest.popFirst() {
            var item = file.entries[index]
            if item.photo != nil, let whole = file.whole { item = try whole(index) }
            bytes += item.photo?.count ?? 0
            // The model names "LogEntry" as this exact class, so the cast holds.
            let entry = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
            entry.id = item.id
            // Keep the time and credit for shifts. Only a tap or a spoken
            // entry goes into Logbook.rememberForUndo.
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
            } else if let thumb = item.photoThumb {
                entry.photoThumb = thumb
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
        // Never a reason to refuse her entries.
        shifts = (try? values.decodeIfPresent([ShiftBlock].self, forKey: .shifts)) ?? nil
    }
}

private extension Backup.Entry {
    init(_ entry: LogEntry, pictures: Bool) {
        // The kind as stored: one this version doesn't know would become a note.
        self.init(id: entry.id ?? UUID(), kind: entry.kindRaw ?? EntryKind.note.rawValue, startedAt: entry.startedAt ?? .now, endedAt: entry.endedAt,
                  amountML: entry.amountML, side: entry.sideRaw, diaper: entry.diaperRaw, note: entry.note, loggedBy: entry.loggedBy,
                  weightGrams: entry.weightGrams, lengthCM: entry.lengthCM, headCM: entry.headCM, temperatureC: entry.temperatureC, label: entry.label,
                  photo: pictures ? entry.photo : entry.hasPhoto ? Data() : nil, photoThumb: pictures ? entry.photoThumb : nil,
                  photoVersion: pictures ? nil : entry.photoThumb.map(Backup.photoVersion), createdAt: entry.createdAt)
    }
}
