import Foundation

/// What to say when something couldn't be saved: what happened, and what to do about
/// it. Core Data's own words are "The operation couldn't be completed. (Cocoa error
/// 134030.)", which help nobody with a baby on their arm.
enum SaveTrouble {
    static func words(for error: Error) -> String {
        if case LogbookError.entryGone = error { return "This entry was deleted on another phone. If it belongs in the log, log it again." }
        if AutoBackupWords.isOutOfSpace(error) { return "This phone is out of storage. Free up some space, then try again." }
        // Mina's own errors say what to do.
        if let own = (error as? LocalizedError)?.errorDescription { return own }
        let code = error as NSError
        return "Mina couldn't write to the log on this phone. Try again. If that doesn't help, note it down somewhere else, close Mina in the app switcher and open it again. "
            + "Don't delete Mina: entries that haven't reached iCloud are only on this phone. (\(code.domain) \(code.code))"
    }
}
