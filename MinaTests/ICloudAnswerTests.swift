import XCTest
@testable import Mina

/// "Share with your partner" shows a spinner and can't be tapped again until
/// iCloud has answered, so it has to stop waiting at some point.
final class ICloudAnswerTests: XCTestCase {
    private struct Late: Error {}
    private struct Refused: Error {}

    /// Answers when it likes and doesn't notice being cancelled, like every call
    /// that ends in a completion handler.
    private func answer(after seconds: Double) async -> String {
        await withUnsafeContinuation { done in
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { done.resume(returning: "share") }
        }
    }

    func testStopsWaitingForAnAnswerThatDoesNotCome() async {
        let started = Date.now
        do {
            _ = try await ICloudAnswer.wait(.milliseconds(100), else: Late()) { await self.answer(after: 4) }
            XCTFail("gave an answer")
        } catch {
            XCTAssertTrue(error is Late, "\(error)")
        }
        XCTAssertLessThan(Date.now.timeIntervalSince(started), 2)
    }

    func testAnAnswerInTimeAndARefusalComeThrough() async throws {
        let share = try await ICloudAnswer.wait(.seconds(20), else: Late()) { await self.answer(after: 0.05) }
        XCTAssertEqual(share, "share")
        do {
            _ = try await ICloudAnswer.wait(.seconds(20), else: Late()) { () async throws -> String in throw Refused() }
            XCTFail("gave an answer")
        } catch {
            XCTAssertTrue(error is Refused, "\(error)")
        }
    }
}
