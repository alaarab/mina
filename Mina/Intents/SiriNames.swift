import Foundation

/// The children Siri was last told about. Telling it makes iOS go through every phrase
/// with every amount and weight again, for a minute or more and with gigabytes of memory
/// in iOS 27's simulator, and Mina did that at every launch.
struct SiriNames {
    /// Not among what a new phone gets from a backup. Siri knows nobody there yet.
    var file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("siri-names")
    /// Of Mina and of iOS: after an update of either, the phrases are read anew.
    var version = "\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") \(ProcessInfo.processInfo.operatingSystemVersionString)"

    struct Child: Codable, Equatable {
        var id: UUID?
        var name: String
    }

    private struct Told: Codable {
        var version: String
        var at: Date
        var children: [Child]
    }

    /// iOS can lose them without a word, so once a week it is told again.
    func tell(_ children: [Child], now: Date = .now, by update: () -> Void = { MinaShortcuts.updateAppShortcutParameters() }) {
        if let told = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Told.self, from: $0) }),
           told.version == version, told.children == children, (-1..<7 * 86_400).contains(now.timeIntervalSince(told.at)) { return }
        update()
        try? JSONEncoder().encode(Told(version: version, at: now, children: children)).write(to: file, options: .atomic)
    }
}
