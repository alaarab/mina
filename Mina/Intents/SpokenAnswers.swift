import AppIntents
import CoreData
import Foundation

/// What Siri says. A parent hears it once, holding a baby, and can't look back at it: what
/// was asked for comes first, then what else is of use, and nothing twice.

// MARK: When she can't

/// Why nothing was logged, and what to do. The sentences on the screens are to be read,
/// with the way through Settings in them: out loud the longest took twelve seconds.
struct SpokenProblem: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
    let words: String
    var errorDescription: String? { words }
    var localizedStringResource: LocalizedStringResource { "\(words)" }

    static func instead(of error: Error) -> Error {
        switch error {
        // Also once iCloud is signed out, or the other parent stopped sharing. "Set up your
        // baby first" sounded as if there had never been one.
        case LogbookError.notSetUp: return SpokenProblem(words: "There's no log on this phone. Open Mina to start one or to get yours back.")
        case LogbookError.viewOnly: return SpokenProblem(words: "Not saved: you can only view this log. The parent who shared it can change that in Mina, under Settings, Sharing.")
        default: return error
        }
    }
}

extension BabyChoice {
    /// `work` with the log of the baby a phrase or a shortcut is about.
    static func perform<T>(for parameter: IntentParameter<BabyEntity?>, _ work: @escaping (NSManagedObjectContext, Baby) throws -> T) async throws -> T {
        try await named(parameter) { try await Logbook.shared.perform(babyID: $0, work) }
    }

    static func named<T>(_ parameter: IntentParameter<BabyEntity?>, _ work: (UUID?) async throws -> T) async throws -> T {
        do { return try await work(resolve(parameter)) } catch { throw SpokenProblem.instead(of: error) }
    }

    /// With two children and none picked, Siri said "Which baby?" and had stopped listening.
    /// Now she waits for the name, and the Action button has them to tap.
    static func resolve(_ parameter: IntentParameter<BabyEntity?>) async throws -> UUID? {
        try await resolve(parameter.wrappedValue) { babies in
            let picked: BabyEntity? = try await parameter.requestDisambiguation(among: babies, dialog: "Which baby?")
            return picked?.id
        }
    }

    static func resolve(_ chosen: BabyEntity?, among babies: [BabyEntity], selected: UUID?, shown: UUID?, logOpened: Bool, ask: ([BabyEntity]) async throws -> UUID?) async throws -> UUID? {
        do { return try pick(log(of: chosen, among: babies), from: babies.map(\.id), selected: selected, shown: shown, logOpened: logOpened) }
        catch LogbookError.ambiguous { return try await ask(babies) }
    }
}
