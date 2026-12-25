import CoreData
import Foundation

/// The name this phone puts on entries, partner alerts and shifts. Asked for
/// once, where it starts to matter: when a log is first shared, and on the
/// phone that joins it. Always in Settings, under Sharing.
enum YourName {
    static let askedKey = "yourName.asked"

    static func shouldAsk(in defaults: UserDefaults = Prefs.defaults) -> Bool {
        (defaults.string(forKey: Prefs.nameKey) ?? "").trimmingCharacters(in: .whitespaces).isEmpty && !defaults.bool(forKey: askedKey)
    }

    static func save(_ typed: String, in defaults: UserDefaults = Prefs.defaults) {
        let name = typed.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { defaults.set(name, forKey: Prefs.nameKey) }
        defaults.set(true, forKey: askedKey)
    }

    /// After the name on this phone is another than `old`. A shift under the new
    /// one may be this parent's from now on: the alarm has to know tonight, not
    /// at the next feed that is logged.
    static func changed(from old: String, in context: NSManagedObjectContext) {
        guard Prefs.yourName != old.trimmingCharacters(in: .whitespaces) else { return }
        for baby in (try? context.fetch(Baby.request())) ?? [] {
            do { try Shifts.renameOwn(from: old, for: baby, in: context) } catch { NSLog("shifts: \(error)") }
        }
        FeedAlerts.refresh()
    }

    /// Whether another phone goes by this name in her log. `Shifts.isMyName`
    /// can't tell the two apart, so both would ring in either one's shift. Only
    /// the name a phone used last counts, and only lately: not the one its
    /// owner has since changed, nor a phone that was replaced.
    static func isTaken(_ typed: String, in baby: Baby, context: NSManagedObjectContext, now: Date = .now) -> Bool {
        let name = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return false }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND deviceID != nil AND deviceID != %@ AND loggedBy != nil AND createdAt >= %@",
                                        baby, Prefs.deviceID, now.addingTimeInterval(-14 * 86_400) as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        request.fetchLimit = 200
        var latest: [String: String] = [:]
        for entry in (try? context.fetch(request)) ?? [] {
            guard let phone = entry.deviceID, latest[phone] == nil else { continue }
            latest[phone] = entry.loggedBy?.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return latest.values.contains(name)
    }

    /// It can be the same parent's iPad, which is meant to ring too.
    static func takenNotice(_ typed: String) -> String {
        "Another phone also logs as “\(typed.trimmingCharacters(in: .whitespaces))”. If it's \(Prefs.manyPhones.isEmpty ? "your partner's" : "someone else's"), one of you needs a different name, or both phones ring in either one's shift and neither hears what the other logs. If it's your own, that's fine: it rings in your shifts too, unless its feed alarm is off."
    }
}

/// Her name, in the field at the top of Settings. Saved once the typing is over:
/// letter by letter, half a name went to both phones, and clearing the field
/// left its last letter as her name.
enum BabyName {
    /// Nil keeps the one she has.
    static func toSave(_ typed: String, over saved: String?) -> String? {
        let name = typed.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name == saved ? nil : name
    }

    /// Whether the field takes the name she was just given, here or on the other phone.
    static func follows(_ typed: String, before: String?, isTyping: Bool) -> Bool {
        !isTyping || typed.trimmingCharacters(in: .whitespaces) == before ?? ""
    }
}
