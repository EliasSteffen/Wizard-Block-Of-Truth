import XCTest
@testable import WizardDomain

final class PlayerNamingTests: XCTestCase {
  func testPlaceholderNameEnglish() {
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 1, languageCode: "en"), "Player 1")
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 3, languageCode: "en"), "Player 3")
  }

  func testPlaceholderNameGerman() {
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 1, languageCode: "de"), "Spieler 1")
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 2, languageCode: "de"), "Spieler 2")
  }

  func testIsPlaceholderNameMatchesEnglishAndGerman() {
    XCTAssertTrue(PlayerNaming.isPlaceholderName("Player 2"))
    XCTAssertTrue(PlayerNaming.isPlaceholderName("Spieler 2"))
    XCTAssertTrue(PlayerNaming.isPlaceholderName("  Player 2  "))
  }

  func testIsPlaceholderNameRejectsCustomNames() {
    XCTAssertFalse(PlayerNaming.isPlaceholderName("Alice"))
    for name in ["", "Player", "Player 0", "Player 7", "Player 02", "Player 2 B", "Playerin 2"] {
      XCTAssertFalse(PlayerNaming.isPlaceholderName(name), name)
    }
  }

  func testUnknownLanguageFallsBackToEnglish() {
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 4), "Player 4")
    XCTAssertEqual(PlayerNaming.placeholderName(playerNumber: 4, languageCode: "fr"), "Player 4")
  }
}
