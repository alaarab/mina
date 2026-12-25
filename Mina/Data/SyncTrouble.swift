import Foundation

/// Why iCloud didn't take or bring something, in words a parent can act on.
/// Core Data has no more to say than "CKErrorDomain error 2", which is a full
/// iCloud as often as anything else.
enum SyncTrouble: Equatable {
    /// No room left in the iCloud of the parent whose log it is.
    case full
    case offline
    case other(String)

    /// As `CKError.Code` numbers them, and the key CloudKit packs one refusal per
    /// record under. Written out, so that this runs where CloudKit isn't.
    static let quotaExceeded = 25, networkUnavailable = 3, networkFailure = 4
    static let refusalsKey = "CKPartialErrors"

    init(_ error: Error) {
        let causes = Self.causes(of: error as NSError)
        func isAny(of codes: Int...) -> Bool { causes.contains { $0.domain == "CKErrorDomain" && codes.contains($0.code) } }
        if isAny(of: Self.quotaExceeded) {
            self = .full
        } else if isAny(of: Self.networkUnavailable, Self.networkFailure) || causes.contains(where: { $0.domain == NSURLErrorDomain }) {
            self = .offline
        } else {
            self = .other(error.localizedDescription)
        }
    }

    /// The error and what is packed inside it, one for each record that failed.
    private static func causes(of error: NSError, depth: Int = 0) -> [NSError] {
        guard depth < 4 else { return [] }
        var inside = (error.userInfo[refusalsKey] as? [AnyHashable: Any]).map { Array($0.values) } ?? []
        inside += error.userInfo["NSDetailedErrors"] as? [Any] ?? []
        if let cause = error.userInfo[NSUnderlyingErrorKey] { inside.append(cause) }
        return [error] + inside.compactMap { $0 as? NSError }.flatMap { causes(of: $0, depth: depth + 1) }
    }

    /// Sharing a log for the first time didn't work.
    var whySharingFailed: String {
        switch self {
        case .full: return "Your iCloud storage is full, so the log can't be shared yet. \(Self.makeRoom), then try again."
        case .offline: return "This phone can't reach iCloud right now. Try again once it's online."
        case .other(let text): return text
        }
    }

    fileprivate static let makeRoom = "Make room in the phone's own Settings app, under your name → iCloud"
}

/// What is wrong at the moment, by step ("Your log Export").
struct SyncTroubles: Equatable {
    /// As `SyncMonitor` last had them, for what isn't a view.
    static var latest = SyncTroubles()

    private var current: [String: SyncTrouble] = [:]

    mutating func failed(_ step: String, _ error: Error) { current[step] = SyncTrouble(error) }

    /// Only that step is over its trouble. A log that still comes in says
    /// nothing about what this phone can't send. But it does say it's online.
    mutating func worked(_ step: String) {
        current[step] = nil
        current = current.filter { $0.value != .offline }
        Prefs.defaults.removeObject(forKey: Self.dismissedKey(step))
    }

    var isOffline: Bool { current.values.contains(.offline) }

    /// For Settings: the one a parent has to do something about comes first.
    var line: String? {
        let steps = current.sorted { $0.key < $1.key }
        if let full = steps.first(where: { $0.value == .full }) {
            // What goes into a shared log counts against whoever shared it.
            let words = Self.full(inPartnersLog: full.key.hasPrefix(Self.shared))
            return "\(words.title), so what you log stays on this phone. \(words.remedy)"
        }
        for case (let step, .other(let text)) in steps { return "Problem: \(step): \(text)" }
        return steps.isEmpty ? nil : "No connection to iCloud. What you log is kept and sent later."
    }

    private static func full(inPartnersLog: Bool) -> (title: String, remedy: String) {
        inPartnersLog ? ("\(Prefs.manyPhones.isEmpty ? "Your partner's iCloud storage" : "The iCloud storage of the parent who shared the log") is full", "It's sent once they have made room.")
            : ("Your iCloud storage is full", "\(SyncTrouble.makeRoom), and it's sent.")
    }

    /// For Today: the other parent sees nothing of what is logged here, and
    /// their alarm goes by old feeds. Not while offline, which passes.
    func notSent(inPartnersLog: Bool) -> (title: String, detail: String)? {
        guard current[inPartnersLog ? Self.sharedExport : Self.ownExport] == .full else { return nil }
        let words = Self.full(inPartnersLog: inPartnersLog)
        return (words.title, "What you log stays on this phone. \(words.remedy)")
    }

    /// Waved away on Today, until that step has worked and fails again.
    static func dismissedKey(_ step: String) -> String { "iCloudFull.dismissed.\(step)" }

    /// How `SyncMonitor` names the log a partner shared.
    static let shared = "Shared log"
    static let sharedExport = "Shared log Export", ownExport = "Your log Export"
}
