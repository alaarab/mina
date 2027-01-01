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
/// still coming down from iCloud, can't push a good copy out. One more is made
/// right before a merge or a parent removes the log. After that nothing thins
/// them out.
///
/// A copy is a file as `Backup` writes it, without the pictures. A year of
/// those is tens of megabytes, too much to have twelve times over or in memory
/// at once, so each version is kept once, beside the copies.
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
    /// How much of the pictures is in memory at once while they are put back.
    /// All of them are more than iOS lets Mina hold on an older phone.
    var batch = 10_000_000

    /// What a copy has to leave free on the phone, in bytes: a feed that can't
    /// be saved is worse than a day without a copy. The log needs a few
    /// megabytes to go on: SQLite puts what is saved in a file beside it, until
    /// that is about 4 MB (sqlite.org/wal.html). This is ten times as much, as
    /// other apps want some too.
    static let roomForTheLog = 50_000_000
    /// Pictures are nearly all of a backup, and the log has them already. More
    /// than three times their limit: they are never what fills a phone up.
    static let roomForPictures = 500_000_000

    /// A folder per baby, by id. Mina's exports are never written here, so
    /// nothing a parent saved can be deleted from here.
    let root: URL
    /// Free bytes where the copies go. Not knowing counts as none.
    var freeSpace: (URL) -> Int = { folder in
        // Before the first copy that folder isn't there yet.
        let disk = [folder.path, NSHomeDirectory()].lazy.compactMap { try? FileManager.default.attributesOfFileSystem(forPath: $0) }.first
        return (disk?[.systemFreeSize] as? NSNumber)?.intValue ?? 0
    }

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
        .sorted(by: Self.isNewer)
    }

    /// Two in the same second: a feed came in while the last one was made.
    private static func isNewer(_ one: Copy, _ other: Copy) -> Bool { (one.date, one.entries) > (other.date, other.entries) }

    /// Copies of logs that are no longer on this phone.
    func copies(notOf babyIDs: Set<UUID>) -> [Copy] {
        contents(of: root).compactMap { UUID(uuidString: $0.lastPathComponent) }.filter { !babyIDs.contains($0) }
            .flatMap(copies).sorted(by: Self.isNewer)
    }

    private func contents(of folder: URL) -> [URL] {
        // By name in the folder as it was asked for: what is listed comes back as
        // /private/var for /var, and the same copy wouldn't equal itself.
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { folder.appendingPathComponent($0) }
    }

    private func pictures(in folder: URL) -> [URL] { contents(of: folder).filter { $0.pathExtension == "jpg" } }

    private static func size(of url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

    /// What a copy made now would go without, for the Backups screen. Nothing
    /// interrupts a parent to say so.
    var shortage: String? {
        let free = freeSpace(root)
        if free < Self.roomForTheLog { return "This phone is almost full. Mina makes no new backups until there is more room, so the log can still be saved." }
        return free < Self.roomForPictures ? "This phone is low on storage. New backups go without new photos until there is more room." : nil
    }

    // MARK: Making one

    private static var observer: NSObjectProtocol?
    private static let jobs = SerialTasks()
    private static let awake = BackgroundTime("Making or reading an automatic backup")
    static var isBusy: Bool { awake.isHeld }
    /// While a parent looks at the list, no copy goes: the one they are about to
    /// put back can be the one too many.
    static var isOnScreen = false
    @MainActor private static var openings = 0

    static func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            // UIKit posts this on the main thread.
            let opening: Int = MainActor.assumeIsolated { opened() }
            Task { if await isStillOpen(opening) { jobs.enqueue { await saveAll() } } }
        }
    }

    @MainActor static func opened() -> Int {
        openings += 1
        return openings
    }

    /// The first screen, and whatever a parent opened Mina to log, go first. The
    /// wait goes on while Mina is suspended, and is then over the moment it is
    /// opened again, so only an opening that lasted all of it counts.
    static func isStillOpen(_ opening: Int, after wait: Duration = .seconds(15)) async -> Bool {
        try? await Task.sleep(for: wait)
        return await MainActor.run { opening == openings && UIApplication.shared.applicationState == .active }
    }

    private static func saveAll() async {
        let persistence = PersistenceController.shared
        guard persistence.loadError == nil else { return }
        // The log is in the App Group. iOS ends an app that has a file there
        // locked, as reading does, when it is suspended: finish first.
        awake.begin()
        awake.claim()
        defer { awake.end() }
        let context = persistence.newBackgroundContext()
        await context.perform {
            for baby in ownLogs((try? context.fetch(Baby.request())) ?? [], isShared: persistence.isShared) {
                AutoBackup().trySaving(baby, in: context)
            }
        }
    }

    /// The logs without a copy since a try that didn't work, by id, and since when.
    static let failingKey = "autoBackup.failingSince"

    /// `save`, with a note of whether it worked for the Backups screen. The note
    /// is made first and taken back after, so it also stays when Mina is ended
    /// halfway through.
    func trySaving(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) {
        guard let babyID = baby.id, !hasCopy(of: babyID, from: now) else { return }
        let id = babyID.uuidString
        func note(_ date: Date?) {
            var failing = Prefs.defaults.dictionary(forKey: Self.failingKey) ?? [:]
            failing[id] = date
            Prefs.defaults.set(failing, forKey: Self.failingKey)
        }
        if since(id) == nil { note(now) }
        do {
            try save(baby, in: context, now: now)
            note(nil)
        } catch { NSLog("automatic backup: \(error)") }
    }

    private func since(_ id: String) -> Date? { Prefs.defaults.dictionary(forKey: Self.failingKey)?[id] as? Date }

    /// Since when making a copy hasn't worked. Nil for the first day: the phone
    /// was locked halfway, or it is being made right now, and tomorrow it's fine.
    func failingSince(_ babyID: UUID, now: Date = .now) -> Date? {
        guard let since = since(babyID.uuidString), now.timeIntervalSince(since) > 86_400 else { return nil }
        // Ended after the entries were safe, during the pictures.
        return copies(of: babyID).contains { $0.date >= since } ? nil : since
    }

    private func hasCopy(of babyID: UUID, from day: Date, calendar: Calendar = .current) -> Bool {
        copies(of: babyID).contains { calendar.isDate($0.date, inSameDayAs: day) }
    }

    /// The logs that are this parent's own, not one somebody shared with them.
    static func ownLogs(_ babies: [Baby], isShared: (Baby) -> Bool) -> [Baby] { babies.filter { !isShared($0) } }

    /// Makes today's copy, unless there is one, nothing has changed since the
    /// last, or the log is empty. Older ones go only once it is safely written.
    ///
    /// `isLast`: this log is about to be removed, so there is no tomorrow to
    /// try again. It is made whatever there is from today, takes as long as the
    /// pictures need, and is an error if one of them doesn't fit.
    @discardableResult
    func save(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now, calendar: Calendar = .current, isLast: Bool = false) throws -> Copy? {
        guard let id = baby.id, isLast || !hasCopy(of: id, from: now, calendar: calendar) else { return nil }
        let earlier = copies(of: id)
        var file = try Backup.makeFile(baby: baby, in: context, pictures: false, beforeRemoval: isLast)
        guard !file.entries.isEmpty else { return nil }
        // The same log has to give the same file, or no two would ever match.
        file.entries.sort { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }

        let folder = folder(id)
        try prepare(folder)
        // First, so that trying again on a full phone doesn't leave a copy each
        // time and push the older ones out.
        if isLast { try savePictures(of: baby, to: folder, in: context, all: true) }
        var copy: Copy?
        if try isLast || !isUnchanged(file, since: earlier) {
            let seconds = Int(now.timeIntervalSince1970)
            file.exportedAt = Date(timeIntervalSince1970: TimeInterval(seconds))
            // The newest is the one put back, also after a day with the clock ahead.
            let date = isLast ? max(file.exportedAt, earlier.first.map { $0.date + 1 } ?? .distantPast) : file.exportedAt
            let data = try Backup.encode(file, as: .sortedKeys)
            guard freeSpace(root) - data.count >= Self.roomForTheLog else { throw CocoaError(.fileWriteOutOfSpace) }
            let new = Copy(url: folder.appendingPathComponent("\(Int(date.timeIntervalSince1970))-\(file.entries.count).json"), date: date, entries: file.entries.count, bytes: data.count)
            try write(data, to: new.url)
            // Never the new one, also when the clock was ahead and the others look newer.
            for old in Self.surplus([new] + earlier) where old.url != new.url && !Self.isOnScreen { try? FileManager.default.removeItem(at: old.url) }
            dropLoosePictures(in: folder, babyID: id, inUse: Self.pictureKeys(in: file))
            copy = new
        }
        // After the entries, which the copy is for. One that can't be kept now
        // is tried again the next day, changed log or not.
        if !isLast {
            do { try savePictures(of: baby, to: folder, in: context) } catch { NSLog("automatic backup, pictures: \(error)") }
        }
        return copy
    }

    typealias LastCopy = (url: URL?, count: Int)

    /// An empty log leaves no copy.
    func saveLast(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) throws -> LastCopy {
        let copy = try save(baby, in: context, now: now, isLast: true)
        return (copy?.url, copy?.entries ?? 0)
    }

    /// Read the actual copy after the wait for iCloud. Its times are to the second.
    func covers(_ baby: Baby, in context: NSManagedObjectContext, saved: LastCopy) throws -> Bool {
        let file = try Backup.makeFile(baby: baby, in: context, pictures: false, beforeRemoval: true)
        guard let url = saved.url else { return file.entries.isEmpty }
        guard let data = try? Data(contentsOf: url), let copy = try? Backup.decode(data), copy.entries.count == saved.count else { return false }
        let entries = Set(try Backup.decode(try Backup.encode(file, as: [])).entries)
        guard entries.isSubset(of: Set(copy.entries)) else { return false }
        if file.photoCount == 0 { return true }
        guard let id = baby.id else { return false }
        let names = Set(pictures(in: folder(id)).map(\.lastPathComponent))
        let full = Set(file.entries.filter { $0.photo != nil }.map(\.id))
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND photoThumb != nil", baby)
        let attached = try context.fetch(request).filter { $0.id.map(full.contains) == true }
        return attached.count == file.photoCount && attached.allSatisfy { entry in
            guard let id = entry.id, let thumb = entry.photoThumb else { return false }
            return names.contains(Self.pictureKey(id, version: Backup.photoVersion(thumb)))
        }
    }

    /// Whether the last copy already says all this. While the phone is locked
    /// none can be read: that is not a change, and the next opening can tell.
    private func isUnchanged(_ file: Backup.File, since earlier: [Copy]) throws -> Bool {
        guard !earlier.isEmpty else { return false }
        for copy in earlier {
            guard let saved = try? Data(contentsOf: copy.url) else { continue }
            var file = file
            file.exportedAt = copy.date
            return try Backup.encode(file, as: .sortedKeys) == saved
        }
        throw CocoaError(.fileReadNoPermission)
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

    /// Older copies can only ask for a picture by entry id.
    private static func pictureKey(_ id: UUID, version: String?) -> String {
        guard let version else { return id.uuidString }
        return "\(id.uuidString)-\(version).jpg"
    }

    private static func pictureKeys(in file: Backup.File) -> Set<String> {
        Set(file.entries.compactMap { $0.photo == nil ? nil : pictureKey($0.id, version: $0.photoVersion) })
    }

    /// Adds the ones that aren't here yet, while there is room for them. Named
    /// after the entry and its thumbnail, so a changed picture is a new file.
    /// With `all`, one there is no room for is an error, and only the room the
    /// log needs is kept free.
    private func savePictures(of baby: Baby, to folder: URL, in context: NSManagedObjectContext, all: Bool = false) throws {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND photoThumb != nil", baby)
        let saved = pictures(in: folder)
        let names = Set(saved.map(\.lastPathComponent))
        var room = all ? freeSpace(root) - Self.roomForTheLog
            : min(Self.pictureLimit - saved.reduce(0) { $0 + Self.size(of: $1) }, freeSpace(root) - Self.roomForPictures)
        // A year of them takes longer than iOS lets Mina finish once a parent
        // has left. The rest are for tomorrow.
        let deadline = Date.now.addingTimeInterval(5)
        for entry in try context.fetch(request) {
            guard all || (room > 0 && Date.now < deadline) else { return }
            guard let id = entry.id, let thumb = entry.photoThumb else { continue }
            let name = Self.pictureKey(id, version: Backup.photoVersion(thumb))
            guard !names.contains(name) else { continue }
            // One in memory at a time.
            try autoreleasepool {
                defer { context.refresh(entry, mergeChanges: false) }
                guard let picture = entry.photo else { return }
                guard picture.count <= room else {
                    if all { throw CocoaError(.fileWriteOutOfSpace) }
                    return
                }
                try write(picture, to: folder.appendingPathComponent(name))
                room -= picture.count
            }
        }
    }

    private static func entryID(ofPicture url: URL) -> String { String(url.lastPathComponent.prefix(36)) }

    /// A deleted or replaced picture stays as long as a copy needs it.
    private func dropLoosePictures(in folder: URL, babyID: UUID, inUse: Set<String>) {
        var loose = pictures(in: folder).filter { !inUse.contains($0.lastPathComponent) }
        for copy in copies(of: babyID) where !loose.isEmpty {
            // One that can't be read may still need its pictures.
            guard let data = try? Data(contentsOf: copy.url), let file = try? Backup.decode(data) else { return }
            let needed = Self.pictureKeys(in: file)
            loose.removeAll { needed.contains($0.lastPathComponent) || needed.contains(Self.entryID(ofPicture: $0)) }
        }
        for url in loose { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Going back

    /// What a copy has that the log doesn't.
    func missing(from copy: Copy, in baby: Baby, context: NSManagedObjectContext) throws -> Backup.File {
        var file = try Backup.decode(try Data(contentsOf: copy.url))
        let known = try Logbook.shared.entryIDs(for: baby, in: context)
        file.differences = try Backup.differences(file, from: baby, in: context, automatic: true)
        file.entries.removeAll { known.contains($0.id) }
        return file
    }

    /// Puts that back the way a file is imported: nothing in the log changes.
    /// Stopped halfway, what is back is whole, and the rest is still missing
    /// from the log: going back to the copy again puts it there.
    func restore(_ copy: Copy, to baby: Baby, in context: NSManagedObjectContext, report: (Int) -> Void = { _ in }) throws -> (entries: Int, lostPictures: Int) {
        Self.awake.begin()
        Self.awake.claim()
        defer { Self.awake.end() }
        let file = try missing(from: copy, in: baby, context: context)
        var picturesByKey: [String: URL] = [:]
        for url in pictures(in: copy.url.deletingLastPathComponent()) {
            picturesByKey[url.lastPathComponent] = url
            let id = Self.entryID(ofPicture: url)
            if picturesByKey[id] == nil { picturesByKey[id] = url }
        }
        var lost = 0
        func picture(of entry: Backup.Entry) throws -> Data? {
            let key = Self.pictureKey(entry.id, version: entry.photoVersion)
            guard let url = picturesByKey[key] else { lost += 1; return nil }
            do { return try Data(contentsOf: url) } catch {
                // With the phone locked the copy can't be read either. That is a
                // reason to stop, not to put the entry back without its picture.
                _ = try Data(contentsOf: copy.url)
                lost += 1
                return nil
            }
        }
        // Newest first: a timer is over by the time the next one starts, so that
        // one has to be in the log before it.
        var rest = file.entries.sorted { ($0.startedAt, $0.endedAt == nil ? 0 : 1) > ($1.startedAt, $1.endedAt == nil ? 0 : 1) }[...]
        var added = 0
        do {
            while !rest.isEmpty {
                try autoreleasepool {
                    var part = file, bytes = 0
                    part.entries = []
                    while var entry = rest.popFirst() {
                        if entry.photo != nil { entry.photo = try picture(of: entry) }
                        bytes += entry.photo?.count ?? 0
                        part.entries.append(entry)
                        if bytes >= batch { break }
                    }
                    added += try Backup.add(part, to: baby, in: context)
                    context.refreshAllObjects()   // lets go of the pictures
                }
            }
        } catch { throw added > 0 ? Backup.Stopped(added: added, cause: error) : error }
        report(file.differences)
        return (added, lost)
    }

    struct RemovalInProgress: LocalizedError {
        var errorDescription: String? { "Wait until Mina finishes removing the log, then try again." }
    }

    /// For a parent who wants something they deleted gone from here as well.
    func deleteAll() throws {
        guard !RemoveBaby.isWorking else { throw RemovalInProgress() }
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }
}
