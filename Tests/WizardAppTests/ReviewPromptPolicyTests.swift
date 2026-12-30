import XCTest
@testable import WizardApp

final class ReviewPromptPolicyTests: XCTestCase {
  private let gameA = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
  private let gameB = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
  private let gameC = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!
  private let gameD = UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!

  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private let day: TimeInterval = 24 * 60 * 60

  private func makePolicy(_ defaults: UserDefaults, appVersion: String, daysAfterStart days: Double) -> ReviewPromptPolicy {
    let date = start.addingTimeInterval(days * day)
    return ReviewPromptPolicy(defaults: defaults, appVersion: appVersion, now: { date })
  }

  private func makeDefaults() -> UserDefaults {
    let suiteName = "ReviewPromptPolicyTests.\(UUID().uuidString)"
    addTeardownBlock {
      UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }
    return UserDefaults(suiteName: suiteName)!
  }

  func testFirstFinishedGameDoesNotRequestReview() {
    let policy = ReviewPromptPolicy(defaults: makeDefaults(), appVersion: "1.1")

    XCTAssertFalse(policy.recordFinishedGame(gameA))
    XCTAssertEqual(policy.finishedGameCount, 1)
  }

  func testSecondDistinctFinishedGameRequestsReview() {
    let policy = ReviewPromptPolicy(defaults: makeDefaults(), appVersion: "1.1")

    XCTAssertFalse(policy.recordFinishedGame(gameA))
    XCTAssertTrue(policy.recordFinishedGame(gameB))
    XCTAssertEqual(policy.finishedGameCount, 2)
  }

  func testSameGameIsCountedOnlyOnce() {
    let policy = ReviewPromptPolicy(defaults: makeDefaults(), appVersion: "1.1")

    XCTAssertFalse(policy.recordFinishedGame(gameA))
    XCTAssertFalse(policy.recordFinishedGame(gameA))
    XCTAssertEqual(policy.finishedGameCount, 1)

    XCTAssertTrue(policy.recordFinishedGame(gameB))
  }

  func testRequestsAtMostOncePerAppVersion() {
    let defaults = makeDefaults()
    let v11 = makePolicy(defaults, appVersion: "1.1", daysAfterStart: 0)

    XCTAssertFalse(v11.recordFinishedGame(gameA))
    XCTAssertTrue(v11.recordFinishedGame(gameB))
    XCTAssertFalse(makePolicy(defaults, appVersion: "1.1", daysAfterStart: 90).recordFinishedGame(gameC))
    XCTAssertEqual(v11.finishedGameCount, 3)

    XCTAssertTrue(makePolicy(defaults, appVersion: "1.2", daysAfterStart: 90).recordFinishedGame(gameD))
  }

  func testNewVersionWaitsForThePauseAfterTheLastRequest() {
    let defaults = makeDefaults()
    let v11 = makePolicy(defaults, appVersion: "1.1", daysAfterStart: 0)
    XCTAssertFalse(v11.recordFinishedGame(gameA))
    XCTAssertTrue(v11.recordFinishedGame(gameB))

    XCTAssertFalse(makePolicy(defaults, appVersion: "1.2", daysAfterStart: 59.9).recordFinishedGame(gameC))
    XCTAssertTrue(makePolicy(defaults, appVersion: "1.2", daysAfterStart: 60).recordFinishedGame(gameD))
  }

  func testPauseStartsAgainWithEveryRequest() {
    let defaults = makeDefaults()
    let v11 = makePolicy(defaults, appVersion: "1.1", daysAfterStart: 0)
    XCTAssertFalse(v11.recordFinishedGame(gameA))
    XCTAssertTrue(v11.recordFinishedGame(gameB))
    XCTAssertTrue(makePolicy(defaults, appVersion: "1.2", daysAfterStart: 70).recordFinishedGame(gameC))

    XCTAssertFalse(makePolicy(defaults, appVersion: "1.3", daysAfterStart: 100).recordFinishedGame(gameD))
  }

  func testClockMovedBackDoesNotExtendThePause() {
    let defaults = makeDefaults()
    let v11 = makePolicy(defaults, appVersion: "1.1", daysAfterStart: 0)
    XCTAssertFalse(v11.recordFinishedGame(gameA))
    XCTAssertTrue(v11.recordFinishedGame(gameB))

    XCTAssertTrue(makePolicy(defaults, appVersion: "1.2", daysAfterStart: -400).recordFinishedGame(gameC))
  }

  /// App 1.3 and older stored only the version of the last request.
  func testRequestWithoutStoredDateOnlyCountsForItsVersion() {
    let defaults = makeDefaults()
    defaults.set([gameA.uuidString, gameB.uuidString], forKey: ReviewPromptPolicy.DefaultsKey.finishedGameIDs)
    defaults.set("1.3.0", forKey: ReviewPromptPolicy.DefaultsKey.lastPromptedVersion)

    XCTAssertFalse(makePolicy(defaults, appVersion: "1.3.0", daysAfterStart: 0).recordFinishedGame(gameC))
    XCTAssertTrue(makePolicy(defaults, appVersion: "1.4.0", daysAfterStart: 0).recordFinishedGame(gameD))
  }

  func testRefinishedGameDoesNotRequestReviewInNewVersion() {
    let defaults = makeDefaults()
    let v11 = makePolicy(defaults, appVersion: "1.1", daysAfterStart: 0)
    XCTAssertFalse(v11.recordFinishedGame(gameA))
    XCTAssertTrue(v11.recordFinishedGame(gameB))

    let v12 = makePolicy(defaults, appVersion: "1.2", daysAfterStart: 90)
    XCTAssertFalse(v12.recordFinishedGame(gameA))
    XCTAssertEqual(v12.finishedGameCount, 2)
    XCTAssertTrue(v12.recordFinishedGame(gameC))
  }

  func testCountsPersistAcrossInstances() {
    let defaults = makeDefaults()

    XCTAssertFalse(ReviewPromptPolicy(defaults: defaults, appVersion: "1.1").recordFinishedGame(gameA))
    XCTAssertTrue(ReviewPromptPolicy(defaults: defaults, appVersion: "1.1").recordFinishedGame(gameB))
  }

  func testDoesNotRequestReviewWithoutAppVersionButStillCounts() {
    let defaults = makeDefaults()
    let unversioned = ReviewPromptPolicy(defaults: defaults, appVersion: nil)

    XCTAssertFalse(unversioned.recordFinishedGame(gameA))
    XCTAssertFalse(unversioned.recordFinishedGame(gameB))
    XCTAssertEqual(unversioned.finishedGameCount, 2)

    let versioned = ReviewPromptPolicy(defaults: defaults, appVersion: "1.1")
    XCTAssertTrue(versioned.recordFinishedGame(gameC))
  }
}
