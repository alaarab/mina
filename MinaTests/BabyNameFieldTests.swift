import XCTest
@testable import Mina

/// Her name in Settings goes to both phones, the widgets and Siri.
final class BabyNameFieldTests: XCTestCase {
    /// Clearing "Mina" to type "Mila" left "M" on both phones, and stayed that
    /// way if the parent thought better of it.
    func testAnEmptiedFieldKeepsTheNameFromBefore() {
        XCTAssertNil(BabyName.toSave("", over: "Mina"))
        XCTAssertNil(BabyName.toSave("   ", over: "Mina"))
    }

    /// Renamed on the other phone while Settings was open here.
    func testANameFromTheOtherPhoneShowsUnlessOneIsBeingTyped() {
        XCTAssertTrue(BabyName.follows("Mina", before: "Mina", isTyping: true))
        XCTAssertFalse(BabyName.follows("Mil", before: "Mina", isTyping: true))
        XCTAssertTrue(BabyName.follows("Mil", before: "Mina", isTyping: false))
    }

    func testOnlyAnotherNameIsSaved() {
        XCTAssertEqual(BabyName.toSave(" Mila ", over: "Mina"), "Mila")
        XCTAssertNil(BabyName.toSave("Mina ", over: "Mina"))
        XCTAssertEqual(BabyName.toSave("Mina", over: nil), "Mina")
    }
}
