import XCTest
@testable import Mina

/// A sitter or a grandparent who may see the log and not change it.
final class ViewOnlyInviteTests: XCTestCase {
    private typealias Person = ShareManager.Participant

    /// Apple doesn't say what its sheet starts with where it offers both.
    func testTheFirstInviteCanOnlyBeWhatItsButtonSays() {
        XCTAssertEqual(ShareAccess.offered(isOwner: true, hasOthers: false), [.change, .view], "a partner comes first")
        XCTAssertTrue(ShareAccess.change.allowsChange)
        XCTAssertFalse(ShareAccess.change.allowsView)
        XCTAssertTrue(ShareAccess.view.allowsView)
        XCTAssertFalse(ShareAccess.view.allowsChange)
    }

    /// With one of the two missing, the sheet could change what those on the log already may do.
    func testWithSomebodyOnTheLogTheSheetHasBoth() {
        XCTAssertEqual(ShareAccess.offered(isOwner: true, hasOthers: true), [.either])
        XCTAssertEqual(ShareAccess.offered(isOwner: false, hasOthers: true), [.either])
        XCTAssertEqual(ShareAccess.offered(isOwner: false, hasOthers: false), [.either], "not heard of the others yet: a guest still can't share it")
        XCTAssertTrue(ShareAccess.either.allowsChange && ShareAccess.either.allowsView)
    }

    /// An invite that isn't accepted yet said only "invited", whatever it was for.
    func testSettingsSaysWhatEachMayDo() {
        func rights(owner: Bool = false, writes: Bool, accepted: Bool = true) -> String {
            Person(id: "1", name: "Ada", isOwner: owner, canWrite: writes, accepted: accepted).rights
        }
        XCTAssertEqual(rights(owner: true, writes: true), "owner")
        XCTAssertEqual(rights(writes: true), "can make changes", "docs/two-phones.md looks for these words")
        XCTAssertEqual(rights(writes: false), "view only")
        XCTAssertEqual(rights(writes: true, accepted: false), "invited, can make changes")
        XCTAssertEqual(rights(writes: false, accepted: false), "invited, view only")
    }

    /// "Let everyone make changes" was for one who couldn't log, and would have let in all the others.
    func testTheButtonSaysWhoItIsFor() {
        XCTAssertEqual(Person(id: "1", name: "Ada", isOwner: false, canWrite: false, accepted: true).allowTitle, "Let Ada make changes")
        XCTAssertEqual(Person(id: "1", name: Person.unnamed, isOwner: false, canWrite: false, accepted: false).allowTitle, "Let this person make changes")
    }

    func testTwoWhomICloudCantNameYetAreTwoPeople() {
        XCTAssertEqual(Person.ids(["_owner", nil, "ada@example.com", nil]), ["_owner", "person 1", "ada@example.com", "person 3"])
    }

    func testWhoeverCanOnlyViewIsToldWhomToAsk() throws {
        let words = try XCTUnwrap(LogbookError.viewOnly.errorDescription)
        XCTAssertTrue(words.hasSuffix("open Settings → Sharing on their phone and let you make changes."), words)
    }
}
