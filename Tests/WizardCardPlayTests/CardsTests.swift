import WizardDomain
import XCTest
@testable import WizardCardPlay

final class CardsTests: XCTestCase {
  func testDeckHasSixtyDifferentCards() {
    let deck = Deck.cards(with: [])
    XCTAssertEqual(deck.count, 60)
    XCTAssertEqual(Set(deck).count, 60)
    XCTAssertEqual(deck.filter { $0.number != nil }.count, 52)
  }

  func testSpecialCardsJoinTheDeck() {
    let deck = Deck.cards(with: [.bomb, .cloud])
    XCTAssertEqual(deck.count, 62)
    XCTAssertTrue(deck.contains("bomb"))
    XCTAssertTrue(deck.contains("cloud"))
  }

  func testEveryCardSurvivesItsCode() throws {
    let deck = Deck.cards(with: SpecialCard.edition30)
    XCTAssertEqual(Set(deck.map(\.code)).count, deck.count)
    let decoded = try JSONDecoder().decode([PlayingCard].self, from: JSONEncoder().encode(deck))
    XCTAssertEqual(decoded, deck)
  }

  func testUnknownCodesAreRefused() {
    for code in ["", "r0", "r14", "x3", "W", "Wx", "r", "unicorn"] {
      XCTAssertNil(PlayingCard(code: code), code)
    }
  }

  func testShufflerKeepsAllCards() {
    let deck = Deck.cards(with: SpecialCard.edition30)
    let shuffled = SystemShuffler().shuffled(deck)
    XCTAssertEqual(Set(shuffled), Set(deck))
    XCTAssertEqual(shuffled.count, deck.count)
  }

  func testTrumpAndSuitMatch() {
    for suit in Suit.allCases {
      XCTAssertEqual(suit.trump.suit, suit)
    }
    XCTAssertNil(Trump.noTrump.suit)
  }
}
