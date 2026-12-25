import CoreData
import XCTest
@testable import Mina

/// What a parent is told on the way back to a copy.
final class AutoBackupWordsTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_780_000_000)

    private func file(_ days: [Double], name: String = "Mina") -> Backup.File {
        Backup.File(babyName: name, birthDate: nil, photoCount: 0, photoBytes: 0, entries: days.map {
            Backup.Entry(id: UUID(), kind: "bottle", startedAt: day.addingTimeInterval($0 * 86_400), endedAt: nil, amountML: 90, side: nil, diaper: nil, note: nil, loggedBy: nil,
                         weightGrams: 0, lengthCM: 0, headCM: 0, temperatureC: 0, label: nil, photo: nil, photoThumb: nil, createdAt: nil)
        })
    }

    private func date(_ days: Double) -> String { day.addingTimeInterval(days * 86_400).formatted(date: .abbreviated, time: .omitted) }

    func testTheQuestionSaysWhatWouldComeBack() throws {
        XCTAssertNil(AutoBackupWords.question(file([]), for: "Mina"))
        let week = try XCTUnwrap(AutoBackupWords.question(file([6, 0, 3]), for: "Mina"))
        XCTAssertTrue(week.contains("has 3 entries that the log doesn't, from \(date(0)) to \(date(6))."), week)
        XCTAssertFalse(week.contains("would go into"), week)
        let one = try XCTUnwrap(AutoBackupWords.question(file([0]), for: "Mina"))
        XCTAssertTrue(one.contains("has 1 entry that the log doesn't, from \(date(0))."), one)
    }

    /// Two logs run together can't be told apart again.
    func testTheQuestionNamesTheLogAnotherBabysEntriesGoInto() throws {
        let words = try XCTUnwrap(AutoBackupWords.question(file([0, 1], name: "Olivia"), for: "Mina"))
        XCTAssertTrue(words.contains("backup of Olivia's log"), words)
        XCTAssertTrue(words.hasSuffix("They would go into Mina's log."), words)
    }

    func testWhatWasPutBack() {
        XCTAssertEqual(AutoBackupWords.putBack(63, lostPictures: 0), "Put back 63 entries.")
        XCTAssertEqual(AutoBackupWords.putBack(1, lostPictures: 1), "Put back 1 entry. 1 photo could not be put back.")
    }

    func testAFullPhoneIsNamedWhicheverLayerNoticed() {
        let posix = NSError(domain: NSPOSIXErrorDomain, code: 28)
        let full: [NSError] = [
            NSError(domain: NSCocoaErrorDomain, code: 640),
            posix,
            NSError(domain: NSCocoaErrorDomain, code: 13, userInfo: ["NSSQLiteErrorDomain": 13]),
            NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [NSUnderlyingErrorKey: posix]),
        ]
        for error in full {
            XCTAssertTrue(AutoBackupWords.isOutOfSpace(error), "\(error)")
            XCTAssertTrue(AutoBackupWords.failure(error).contains("out of storage"))
        }
        for error in [NSError(domain: NSCocoaErrorDomain, code: 13), NSError(domain: NSPOSIXErrorDomain, code: 13), NSError(domain: NSCocoaErrorDomain, code: 134030, userInfo: ["NSSQLiteErrorDomain": 11])] {
            XCTAssertFalse(AutoBackupWords.isOutOfSpace(error), "\(error)")
        }
    }

    func testAFailureSaysTheLogIsUnchangedAndWhatToDo() {
        let errors: [Error] = [NSError(domain: NSCocoaErrorDomain, code: 640), LogbookError.viewOnly, Backup.ImportError.otherBaby(name: "Olivia"), NSError(domain: NSCocoaErrorDomain, code: 4864)]
        for error in errors { XCTAssertTrue(AutoBackupWords.failure(error).hasPrefix("The log hasn't changed. "), "\(error)") }
        XCTAssertTrue(AutoBackupWords.failure(LogbookError.viewOnly).contains("Ask the parent who shared the log"))
        XCTAssertTrue(AutoBackupWords.failure(errors[3]).contains("try another one"))
    }
}
