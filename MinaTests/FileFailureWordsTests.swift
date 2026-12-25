import XCTest
@testable import Mina

/// What Settings says when a file can't be imported or exported.
final class FileFailureWordsTests: XCTestCase {
    /// A year of photos on a phone with 200 MB free. SQLite's reason can come
    /// with words about "Mina.sqlite", as if the log were damaged.
    func testAFullPhoneIsNamed() {
        let full = NSError(domain: NSCocoaErrorDomain, code: 256, userInfo: ["NSSQLiteErrorDomain": 13, NSLocalizedDescriptionKey: "The file “Mina.sqlite” couldn’t be opened."])
        XCTAssertEqual(AutoBackupWords.failure("Import failed", full), "Import failed: this phone is out of storage. Free up some space, then try again.")
    }

    /// A big file goes in a part at a time, so some of it can be in the log.
    func testHowFarItGotIsSaidToo() {
        let full = Backup.Stopped(added: 210, cause: NSError(domain: NSCocoaErrorDomain, code: 256, userInfo: ["NSSQLiteErrorDomain": 13]))
        XCTAssertEqual(AutoBackupWords.failure("Import failed", full), "Import failed: 210 entries are in the log, then this phone ran out of storage. Free up some space, then import the same file again to add the rest.")
        let other = Backup.Stopped(added: 1, cause: LogbookError.viewOnly)
        XCTAssertEqual(AutoBackupWords.failure("Import failed", other), "Import failed: \(other.localizedDescription)")
    }

    func testAnythingElseKeepsItsOwnWords() {
        XCTAssertEqual(AutoBackupWords.failure("Import failed", Backup.ImportError.otherBaby(name: "Olivia")),
                       "Import failed: That is Olivia's backup. Choose Olivia under Settings → Baby first, then import it.")
    }
}
