import Foundation
import WizardDomain
import XCTest
@testable import WizardCardPlay

/// The rule table for a single trick. Seats are numbered in playing order.
final class TrickTests: XCTestCase {
  private let seats = (0..<6).map { _ in UUID() }

  private func trick(_ cards: [PlayingCard], declared: [Int: Declaration] = [:], copies: PlayingCard? = nil) -> Trick {
    Trick(
      leader: seats[0],
      plays: cards.enumerated().map { index, card in
        PlayedCard(
          seat: seats[index], card: card, copy: card == "vampire" ? copies : nil, declaration: declared[index]
        )
      }
    )
  }

  private func winner(
    _ cards: [PlayingCard], trump: Suit? = nil, declared: [Int: Declaration] = [:], copies: PlayingCard? = nil
  ) -> Int? {
    CompletedTrick(trick: trick(cards, declared: declared, copies: copies), trump: trump).winner
      .flatMap { seats.firstIndex(of: $0) }
  }

  // MARK: - Basic game

  func testHighestCardOfTheLeadSuitWins() {
    XCTAssertEqual(winner(["b5", "b3", "b7", "r13"]), 2)
  }

  func testAnyTrumpBeatsTheLeadSuit() {
    XCTAssertEqual(winner(["b13", "r1", "b2"], trump: .red), 1)
    XCTAssertEqual(winner(["b13", "r1", "r4"], trump: .red), 2)
  }

  func testFirstWizardBeatsEverything() {
    XCTAssertEqual(winner(["r13", "Wb", "Wr"], trump: .red), 1)
    XCTAssertEqual(winner(["Wg", "r13", "Wr"], trump: .red), 0)
  }

  func testJesterLosesAndTheNextCardSetsTheSuit() {
    XCTAssertEqual(winner(["Jb", "r7", "r3"]), 1)
    XCTAssertEqual(winner(["Jb", "Jr", "y1"]), 2)
  }

  func testOnlyJestersGoToTheFirst() {
    XCTAssertEqual(winner(["Jy", "Jr", "Jb"]), 0)
  }

  func testPrefixIsTheTrickAsItWas() {
    let whole = trick(["Jb", "r7", "b3"])
    XCTAssertEqual(whole.prefix(0), trick([]))
    XCTAssertEqual(whole.prefix(1).leadSuit, .open)
    XCTAssertEqual(whole.prefix(2), trick(["Jb", "r7"]))
    XCTAssertEqual(whole.prefix(3), whole)
  }

  func testLeadSuit() {
    XCTAssertEqual(trick([]).leadSuit, .open)
    XCTAssertEqual(trick(["b5", "r3"]).leadSuit, .suit(.blue))
    XCTAssertEqual(trick(["Wb", "r3"]).leadSuit, Trick.LeadSuit.none)
    XCTAssertEqual(trick(["Jb"]).leadSuit, .open)
    XCTAssertEqual(trick(["Jb", "r3", "b5"]).leadSuit, .suit(.red))
    XCTAssertEqual(trick(["Jb", "Wr", "b5"]).leadSuit, Trick.LeadSuit.none)
    XCTAssertEqual(trick(["b5", "Wr"]).leadSuit, .suit(.blue), "A Wizard later on doesn't change the suit.")
  }

  func testFollowingSuit() {
    let hand: [PlayingCard] = ["b3", "b9", "r4", "Wg", "Jy", "dragon"]
    XCTAssertEqual(trick(["b5"]).playableCards(from: hand), ["b3", "b9", "Wg", "Jy", "dragon"])
    XCTAssertEqual(trick(["g5"]).playableCards(from: hand), hand)
    XCTAssertEqual(trick([]).playableCards(from: hand), hand)
    XCTAssertEqual(trick(["Wb"]).playableCards(from: hand), hand)
    XCTAssertEqual(trick(["Jb"]).playableCards(from: hand), hand)
  }

  // MARK: - Special cards

  func testDragonBeatsWizards() {
    XCTAssertEqual(winner(["Wb", "dragon", "r13"], trump: .red), 1)
  }

  func testFairyOnlyBeatsTheDragon() {
    XCTAssertEqual(winner(["dragon", "Wb", "fairy"]), 2)
    XCTAssertEqual(winner(["fairy", "Jb", "Jr"]), 1, "Lower than a Jester.")
    XCTAssertEqual(winner(["fairy", "b1"]), 1)
  }

  func testWitchIsLowestOfAll() {
    XCTAssertEqual(winner(["witch", "fairy"]), 1)
    XCTAssertEqual(winner(["witch", "Jb"]), 1)
  }

  func testNobodyWinsWithABomb() {
    let completed = CompletedTrick(trick: trick(["b5", "bomb", "b9"]), trump: nil)
    XCTAssertNil(completed.winner)
    XCTAssertEqual(completed.nextLeader, seats[2], "Whoever would have won leads.")
  }

  func testJugglerIsSevenAndAHalf() {
    XCTAssertEqual(winner(["r7", "juggler", "r5"], declared: [1: .suit(.red)]), 1)
    XCTAssertEqual(winner(["r8", "juggler", "r5"], declared: [1: .suit(.red)]), 0)
    XCTAssertEqual(winner(["r8", "juggler"], trump: .blue, declared: [1: .suit(.blue)]), 1)
  }

  func testCloudIsNineAndThreeQuarters() {
    XCTAssertEqual(winner(["r9", "cloud"], declared: [1: .suit(.red)]), 1)
    XCTAssertEqual(winner(["r10", "cloud"], declared: [1: .suit(.red)]), 0)
    XCTAssertEqual(winner(["r10", "cloud"], declared: [1: .suit(.green)]), 0)
  }

  func testShapeshifterIsWhatItWasDeclared() {
    XCTAssertEqual(winner(["b13", "shapeshifter"], declared: [1: .wizard]), 1)
    XCTAssertEqual(winner(["b1", "shapeshifter"], declared: [1: .jester]), 0)
    XCTAssertEqual(trick(["shapeshifter"], declared: [0: .wizard]).leadSuit, Trick.LeadSuit.none)
    XCTAssertEqual(trick(["shapeshifter"], declared: [0: .jester]).leadSuit, .open)
  }

  func testSpecialCardsAsFirstCard() {
    XCTAssertEqual(trick(["dragon"]).leadSuit, Trick.LeadSuit.none, "Like a Wizard.")
    for card: PlayingCard in ["fairy", "bomb", "witch"] {
      XCTAssertEqual(trick([card]).leadSuit, .open, "Like a Jester.")
    }
    XCTAssertEqual(trick(["cloud"], declared: [0: .suit(.green)]).leadSuit, .suit(.green))
    XCTAssertEqual(trick(["juggler"], declared: [0: .suit(.green)]).leadSuit, .suit(.green))
  }

  func testVampireIsTheTurnedUpCard() {
    XCTAssertEqual(winner(["b9", "vampire"], copies: "b10"), 1)
    XCTAssertEqual(winner(["b11", "vampire"], copies: "b10"), 0)
    XCTAssertEqual(winner(["b11", "vampire", "Wb"], copies: "Wr"), 1)
    XCTAssertEqual(winner(["Wb", "vampire"], copies: "dragon"), 1)
    XCTAssertNil(winner(["Wb", "vampire"], copies: "bomb"))
    XCTAssertEqual(trick(["vampire"], copies: "g4").leadSuit, .suit(.green))
  }

  /// Whatever lies on the table: someone wins unless a Bomb is there, and there is always a next leader.
  func testEveryCombinationHasAResult() {
    let sample: [PlayingCard] = [
      "b1", "b13", "r1", "r13", "Wb", "Wr", "Jb", "Jr", "dragon", "fairy", "bomb", "witch", "juggler", "cloud",
      "shapeshifter",
    ]
    for first in sample {
      for second in sample where second != first {
        for third in sample where third != first && third != second {
          let cards = [first, second, third]
          let declared: [Int: Declaration] = Dictionary(uniqueKeysWithValues: cards.enumerated().compactMap {
            switch $1 {
            case "juggler", "cloud": return ($0, .suit(.red))
            case "shapeshifter": return ($0, .wizard)
            default: return nil
            }
          })
          let completed = CompletedTrick(trick: trick(cards, declared: declared), trump: .red)
          XCTAssertEqual(completed.winner == nil, cards.contains("bomb"))
          XCTAssertTrue(seats.prefix(3).contains(completed.nextLeader))
          if cards.contains("bomb") {
            let bomber = seats[cards.firstIndex(of: "bomb")!]
            XCTAssertNotEqual(completed.nextLeader, bomber)
          }
        }
      }
    }
  }
}
