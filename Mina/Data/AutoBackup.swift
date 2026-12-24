import CoreData
import Foundation
import UIKit

/// Copies of the log Mina makes by itself, so a parent can go back to before a
/// mistake: entries deleted last week, or a shared log that is gone.
///
/// One a day, soon after Mina is first opened, if anything has changed. The
/// newest seven stay, then one a week for four more weeks: a slip is mostly
/// noticed the next day, a gap in the log at the next monthly checkup. The
/// fullest copy stays whatever its age, so a log that lost its entries, or is
/// still coming down from iCloud, can't push a good copy out.
///
/// A copy is a file as `Backup` writes it, without the pictures. A year of
/// those is tens of megabytes, too much to have twelve times over or in memory
/// at once, so each is kept once, beside the copies.
///
/// What this does not protect against: the copies are on this phone only.
/// Losing it, erasing it or deleting Mina takes them along, and they are left
/// out of iPhone backups, which they would swell. For that there is iCloud and
/// "Export everything to a file". Going back only adds entries that are
/// missing: one that was edited stays as it is, and so does its picture.
///
/// Only the phone of the parent whose log it is makes copies. When they stop
/// sharing, the log goes from the partner's phone, and weeks of copies of it
/// must not stay behind there.
struct AutoBackup {
    struct Copy: Identifiable, Equatable {
        let url: URL
        let date: Date
        let entries: Int
        var bytes = 0
        var id: URL { url }
    }

    static let daily = 7
    static let weekly = 4
    /// Per log, in bytes. An entry takes 240, so two busy years are 5 MB a copy.
    /// Pictures past their limit are left out; the entries never are.
    static let copyLimit = 50_000_000
    static let pictureLimit = 150_000_000

    /// A folder per baby, by id. Mina's exports are never written here, so
    /// nothing a parent saved can be deleted from here.
    let root: URL

    init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)) {
        self.root = root
    }

    private func folder(_ babyID: UUID) -> URL { root.appendingPathComponent(babyID.uuidString, isDirectory: true) }

    // MARK: What there is

    /// Newest first. The name holds the date and how many entries are inside,
    /// so a list opens no files.
    func copies(of babyID: UUID) -> [Copy] {
        contents(of: folder(babyID)).compactMap { url in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
            guard url.pathExtension == "json", parts.count == 2, let seconds = TimeInterval(parts[0]), let entries = Int(parts[1]) else { return nil }
            return Copy(url: url, date: Date(timeIntervalSince1970: seconds), entries: entries, bytes: Self.size(of: url))
        }
        .sorted { $0.date > $1.date }
    }

    /// Copies of logs that are no longer on this phone.
    func copies(notOf babyIDs: Set<UUID>) -> [Copy] {
        contents(of: root).compactMap { UUID(uuidString: $0.lastPathComponent) }.filter { !babyIDs.contains($0) }
            .flatMap(copies).sorted { $0.date > $1.date }
    }

    private func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }

    private func pictures(in folder: URL) -> [URL] { contents(of: folder).filter { $0.pathExtension == "jpg" } }

    private static func size(of url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

    // MARK: Making one

    private static var observer: NSObjectProtocol?
    private static let jobs = SerialTasks()

    static func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            jobs.enqueue { await saveAll() }
        }
    }

    private static func saveAll() async {
        // The first screen, and whatever a parent opened Mina to log, go first.
        try? await Task.sleep(for: .seconds(15))
        let persistence = PersistenceController.shared
        guard persistence.loadError == nil else { return }
        let context = persistence.newBackgroundContext()
        await context.perform {
            for baby in ownLogs((try? context.fetch(Baby.request())) ?? [], isShared: persistence.isShared) {
                do { try AutoBackup().save(baby, in: context) } catch { NSLog("automatic backup: \(error)") }
            }
        }
    }

    /// The logs that are this parent's own, not one somebody shared with them.
    static func ownLogs(_ babies: [Baby], isShared: (Baby) -> Bool) -> [Baby] { babies.filter { !isShared($0) } }

    /// Makes today's copy, unless there is one, nothing has changed since the
    /// last, or the log is empty. Older ones go only once it is safely written.
    @discardableResult
    func save(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now, calendar: Calendar = .current) throws -> Copy? {
        guard let id = baby.id else { return nil }
        let earlier = copies(of: id)
        guard !earlier.contains(where: { calendar.isDate($0.date, inSameDayAs: now) }) else { return nil }
        var file = try Backup.makeFile(baby: baby, in: context, pictures: false)
        guard !file.entries.isEmpty else { return nil }
        // The same log has to give the same file, or no two would ever match.
        file.entries.sort { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }

        let folder = folder(id)
        try prepare(folder)
        // A picture that can't be kept is no reason to go without the entries.
        do { try savePictures(of: baby, to: folder, in: context) } catch { NSLog("automatic backup, pictures: \(error)") }
        if let last = earlier.first, let saved = try? Data(contentsOf: last.url) {
            file.exportedAt = last.date
            if try Backup.encode(file, as: .sortedKeys) == saved { return nil }
        }
        let seconds = Int(now.timeIntervalSince1970)
        file.exportedAt = Date(timeIntervalSince1970: TimeInterval(seconds))
        let data = try Backup.encode(file, as: .sortedKeys)
        let copy = Copy(url: folder.appendingPathComponent("\(seconds)-\(file.entries.count).json"), date: file.exportedAt, entries: file.entries.count, bytes: data.count)
        try write(data, to: copy.url)

        for old in Self.surplus([copy] + earlier) { try? FileManager.default.removeItem(at: old.url) }
        dropLoosePictures(in: folder, babyID: id, inUse: Set(file.entries.filter { $0.photo != nil }.map(\.id.uuidString)))
        return copy
    }

    /// The copies that can go.
    static func surplus(_ copies: [Copy]) -> [Copy] {
        let copies = copies.sorted { $0.date > $1.date }
        var keep = Array(copies.prefix(daily))
        // The oldest of each week: were it the newest, every copy would be
        // replaced by the next day's before it got a week old.
        var weeks: [Int: Copy] = [:]
        for copy in copies.dropFirst(daily) { weeks[Int(copy.date.timeIntervalSince1970 / (7 * 86_400))] = copy }
        keep += weeks.values.sorted { $0.date > $1.date }.prefix(weekly)
        while keep.count > 2, keep.reduce(0, { $0 + $1.bytes }) > copyLimit { keep.removeLast() }
        if let most = copies.map(\.entries).max(), let fullest = copies.first(where: { $0.entries == most }) { keep.append(fullest) }
        return copies.filter { !keep.contains($0) }
    }

    private func prepare(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var root = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }

    /// Whole or not at all, and unreadable while the phone is locked.
    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        guard (try? Data(contentsOf: url)) == data else {
            try? FileManager.default.removeItem(at: url)
            throw CocoaError(.fileWriteUnknown)
        }
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    }

    // MARK: Pictures

    /// Adds the ones that aren't here yet, until `pictureLimit`. Named after
    /// the entry and its thumbnail, so a changed picture is a new file.
    private func savePictures(of baby: Baby, to folder: URL, in context: NSManagedObjectContext) throws {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND photoThumb != nil", baby)
        let saved = pictures(in: folder)
        let names = Set(saved.map(\.lastPathComponent))
        var room = Self.pictureLimit - saved.reduce(0) { $0 + Self.size(of: $1) }
        for entry in try context.fetch(request) {
            guard let id = entry.id?.uuidString, let thumb = entry.photoThumb else { continue }
            // FNV-1a, because `hashValue` is different at every launch.
            let hash = thumb.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
            let name = "\(id)-\(String(hash, radix: 16)).jpg"
            guard !names.contains(name) else { continue }
            // One in memory at a time.
            try autoreleasepool {
                defer { context.refresh(entry, mergeChanges: false) }
                guard let picture = entry.photo, picture.count <= room else { return }
                try write(picture, to: folder.appendingPathComponent(name))
                room -= picture.count
                for old in saved where old.lastPathComponent.hasPrefix(id) { try? FileManager.default.removeItem(at: old) }
            }
        }
    }

    private static func entryID(ofPicture url: URL) -> String { String(url.lastPathComponent.prefix(36)) }

    /// A deleted entry's picture stays as long as a copy has the entry. The
    /// copies are only opened when there is such a picture.
    private func dropLoosePictures(in folder: URL, babyID: UUID, inUse: Set<String>) {
        var loose = pictures(in: folder).filter { !inUse.contains(Self.entryID(ofPicture: $0)) }
        for copy in copies(of: babyID) where !loose.isEmpty {
            // One that can't be read may still need its pictures.
            guard let data = try? Data(contentsOf: copy.url), let file = try? Backup.decode(data) else { return }
            let needed = Set(file.entries.filter { $0.photo != nil }.map(\.id.uuidString))
            loose.removeAll { needed.contains(Self.entryID(ofPicture: $0)) }
        }
        for url in loose { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Going back

    /// What a copy has that the log doesn't.
    func missing(from copy: Copy, in baby: Baby, context: NSManagedObjectContext) throws -> Backup.File {
        var file = try Backup.decode(try Data(contentsOf: copy.url))
        let known = try Logbook.shared.entryIDs(for: baby, in: context)
        file.entries.removeAll { known.contains($0.id) }
        return file
    }

    /// Puts that back the way a file is imported: nothing in the log changes.
    func restore(_ copy: Copy, to baby: Baby, in context: NSManagedObjectContext) throws -> (entries: Int, lostPictures: Int) {
        var file = try missing(from: copy, in: baby, context: context)
        let pictures = Dictionary(pictures(in: copy.url.deletingLastPathComponent()).map { (Self.entryID(ofPicture: $0), $0) }) { first, _ in first }
        var lost = 0
        for index in file.entries.indices where file.entries[index].photo != nil {
            file.entries[index].photo = pictures[file.entries[index].id.uuidString].flatMap { try? Data(contentsOf: $0) }
            if file.entries[index].photo == nil { lost += 1 }
        }
        return (try Backup.add(file, to: baby, in: context), lost)
    }

    /// For a parent who wants something they deleted gone from here as well.
    func deleteAll() throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }
}
