import Foundation
import WizardDomain
import XCTest
@testable import WizardCardPlay

/// The effects of the special cards beyond who wins the trick, as written in the rules of the 30-year edition.
final class SpecialCardTests: XCTestCase {
  private func table(handSize: Int = 2, bidding: BiddingStyle = .open) throws -> TestTable {
    try TestTable.atRound(handSize: handSize, specialCards: SpecialCard.edition30, bidding: bidding)
  }

  // MARK: - Turned up for trump

  func testWhichTurnedUpCardLetsTheDealerChoose() throws {
    let chooses: [SpecialCard: Bool] = [
      .dragon: true, .werewolf: true, .juggler: true, .cloud: true, .shapeshifter: true, .vampire: true,
      .fairy: false, .bomb: false, .witch: false,
    ]
    XCTAssertEqual(chooses.count, SpecialCard.allCases.count)
    for (card, dealerChooses) in chooses {
      var test = try table(handSize: 1)
      try test.deal([["b1"], ["b2"], ["b3"]], rest: [.special(card)])
      if dealerChooses {
        XCTAssertEqual(test.table.stage, .choosingTrump(test.ids[0]), card.rawValue)
        XCTAssertFalse(test.view(0).options.allows(.chooseTrump(.noTrump)))
      } else {
        XCTAssertEqual(test.view(0).trump, .noTrump, card.rawValue)
      }
    }
  }

  // MARK: - Werewolf

  func testWerewolfIsSwappedBeforeTheBets() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["werewolf", "g2"]], rest: ["r9"])
    XCTAssertEqual(test.hand(2), ["r9", "g2"])
    XCTAssertEqual(test.view(0).turnedUp, "werewolf")
    XCTAssertEqual(test.view(0).werewolfSwap?.took, "r9")
    XCTAssertEqual(test.table.stage, .choosingTrump(test.ids[2]))
    assertThrows(.notYourTurn) { try test.act(1, .bet(0)) }
    try test.act(2, .chooseTrump(.noTrump))
    XCTAssertEqual(test.table.game.currentRound?.trump, .noTrump)
    XCTAssertEqual(test.table.stage, .bidding(waitingFor: [test.ids[1]]))
  }

  func testWerewolfTakesTheWizardAndTheDealerDoesNotChoose() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["werewolf", "g2"]], rest: ["Wb"])
    XCTAssertEqual(test.table.stage, .choosingTrump(test.ids[2]))
    XCTAssertTrue(test.hand(2).contains("Wb"))
  }

  // MARK: - Shapeshifter

  func testShapeshifterIsDeclaredAfterPlaying() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["shapeshifter", "b2"], ["b13", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("shapeshifter"))
    XCTAssertEqual(test.table.stage, .declaring(test.ids[1]))
    XCTAssertEqual(test.view(1).options, .declare([.wizard, .jester]))
    assertThrows(.notYourTurn) { try test.act(2, .play("b13")) }
    assertThrows(.notAllowed) { try test.act(1, .declare(.suit(.red))) }
    try test.act(1, .declare(.wizard))
    try test.act(2, .play("g2"))
    try test.act(0, .play("r5"))
    XCTAssertEqual(test.seat(test.lastTrick?.winner), 1)
  }

  // MARK: - Bomb

  func testBombTakesATrickOffTheRound() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["bomb", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("b9"))
    try test.act(2, .play("bomb"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .playing(test.ids[1]), "They would have won.")
    try test.act(1, .play("Wr"))
    try test.act(2, .play("g2"))
    try test.act(0, .play("r5"))
    let round = test.table.game.rounds[0]
    XCTAssertTrue(round.isFinalized)
    XCTAssertTrue(round.bombPlayed)
    XCTAssertEqual(test.ids.map { round.entries[$0]?.got }, [0, 1, 0])
  }

  func testTheWitchCanMakeTheBombGoOffTwice() throws {
    var test = try table(handSize: 3)
    try test.deal([["b1", "r5", "y2"], ["witch", "b2", "y9"], ["bomb", "g2", "y3"]], rest: ["r9"])
    try test.bet([0, 0, 0])
    try test.act(1, .play("witch"))
    try test.act(2, .play("bomb"))
    try test.act(0, .play("b1"))
    try test.act(1, .exchange(give: "b2", take: "bomb"))
    XCTAssertEqual(test.table.stage, .playing(test.ids[0]))
    try test.act(0, .play("y2"))
    try test.act(1, .play("bomb"))
    try test.act(2, .play("y3"))
    XCTAssertEqual(test.table.stage, .playing(test.ids[2]))
    try test.act(2, .play("g2"))
    try test.act(0, .play("r5"))
    try test.act(1, .play("y9"))
    let round = test.table.game.rounds[0]
    XCTAssertTrue(round.isFinalized)
    XCTAssertTrue(round.bombPlayed)
    XCTAssertEqual(round.entries.values.reduce(0) { $0 + ($1.got ?? 0) }, 1)
  }

  // MARK: - Cloud

  func testCloudChangesTheWinnersBet() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["cloud", "Wr"], ["b8", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("cloud"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .changingBet(test.ids[1]))
    XCTAssertEqual(test.view(1).options, .changeBet([0, 2]))
    assertThrows(.notAllowed) { try test.act(1, .changeBet(1)) }
    try test.act(1, .changeBet(2))
    XCTAssertEqual(test.table.game.currentRound?.entries[test.ids[1]]?.bet, 2)
    XCTAssertEqual(test.table.game.currentRound?.cloudCardResolved, true)
    XCTAssertEqual(test.table.stage, .playing(test.ids[1]))
    let change = CompletedTrick.BetChange(seat: test.ids[1], old: 1, new: 2)
    XCTAssertEqual(test.view(0).betChange, change)
    try test.act(1, .play("Wr"))
    XCTAssertNil(test.view(0).betChange, "Old news once the next card is on the table.")
  }

  func testCloudKeepsASecretBetSecret() throws {
    var test = try table(bidding: .secret)
    try test.deal([["b1", "r5"], ["cloud", "Wr"], ["b8", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("cloud"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    try test.act(1, .changeBet(2))
    XCTAssertEqual(test.view(0).betChange, CompletedTrick.BetChange(seat: test.ids[1], old: nil, new: nil))
    XCTAssertEqual(test.view(1).betChange, CompletedTrick.BetChange(seat: test.ids[1], old: 1, new: 2))
  }

  /// The computer has to do it like everyone else, however the bets are made.
  func testTheComputerChangesItsBet() throws {
    for bidding in BiddingStyle.allCases {
      var test = try table(bidding: bidding)
      try test.deal([["b1", "r5"], ["cloud", "Wr"], ["b8", "g2"]], rest: ["r9"])
      try test.bet([0, 1, 0])
      try test.act(1, .play("cloud"))
      try test.act(1, .declare(.suit(.blue)))
      try test.act(2, .play("b8"))
      try test.act(0, .play("b1"))
      let action = try XCTUnwrap(HeuristicAgent().action(for: test.view(1)))
      XCTAssertEqual(action, .changeBet(2), "It has won one trick and still holds a Wizard.")
      try test.act(1, action)
      XCTAssertEqual(test.table.game.currentRound?.entries[test.ids[1]]?.bet, 2)
    }
  }

  func testCloudCannotLeaveTheRange() throws {
    var test = try table(handSize: 1)
    try test.deal([["b1"], ["cloud"], ["b8"]], rest: ["r9"])
    try test.bet([0, 0, 0])
    try test.act(1, .play("cloud"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.view(1).options, .changeBet([1]))
    try test.act(1, .changeBet(1))
    XCTAssertTrue(test.table.game.rounds[0].isFinalized)
  }

  func testCloudWithABombChangesNothing() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["cloud", "Wr"], ["bomb", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("cloud"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("bomb"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .playing(test.ids[1]))
  }

  // MARK: - Juggler

  func testJugglerPassesACardToTheLeft() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["juggler", "Wr"], ["b8", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("juggler"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .passing(waitingFor: test.ids))
    try test.act(1, .pass("Wr"))
    XCTAssertEqual(test.table.stage, .passing(waitingFor: [test.ids[0], test.ids[2]]))
    XCTAssertEqual(test.hand(2), ["g2"], "Nobody gets a card before everyone has given one.")
    try test.act(0, .pass("r5"))
    try test.act(2, .pass("g2"))
    XCTAssertEqual((0..<3).map { test.hand($0) }, [["g2"], ["r5"], ["Wr"]])
    XCTAssertEqual(test.table.stage, .playing(test.ids[2]))
  }

  func testJugglerInTheLastTrickPassesNothing() throws {
    var test = try table(handSize: 1)
    try test.deal([["b1"], ["juggler"], ["b8"]], rest: ["r9"])
    try test.bet([0, 0, 0])
    try test.act(1, .play("juggler"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertTrue(test.table.game.rounds[0].isFinalized)
  }

  func testJugglerPassesEvenWithABomb() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["juggler", "Wr"], ["bomb", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("juggler"))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("bomb"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .passing(waitingFor: test.ids))
  }

  // MARK: - Witch

  func testWitchTakesACardOutOfTheTrick() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["witch", "y4"], ["Wb", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("witch"))
    try test.act(2, .play("Wb"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .exchanging(test.ids[1]))
    XCTAssertEqual(test.view(1).options, .exchange(give: ["y4"], take: ["Wb", "b1"]), "Not the Witch herself.")
    try test.act(1, .exchange(give: "y4", take: "Wb"))
    XCTAssertEqual(test.hand(1), ["Wb"])
    XCTAssertEqual(test.view(0).lastTrick?.exchange?.gave, "y4")
    XCTAssertEqual(test.seat(test.lastTrick?.winner), 2, "The trick is already decided.")
    XCTAssertEqual(test.table.stage, .playing(test.ids[2]))
  }

  func testWitchComesAfterTheJuggler() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["witch", "y4"], ["juggler", "g2"]], rest: ["r9"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("witch"))
    try test.act(2, .play("juggler"))
    try test.act(2, .declare(.suit(.green)))
    try test.act(0, .play("b1"))
    try test.act(0, .pass("r5"))
    try test.act(1, .pass("y4"))
    try test.act(2, .pass("g2"))
    XCTAssertEqual(test.view(1).options, .exchange(give: ["r5"], take: ["juggler", "b1"]))
  }

  // MARK: - Vampire

  func testVampireCopiesTheEffectToo() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["vampire", "Wr"], ["b8", "g2"]], rest: ["cloud"])
    try test.act(0, .chooseTrump(.red))
    try test.bet([0, 1, 0])
    try test.act(1, .play("vampire"))
    XCTAssertEqual(test.table.stage, .declaring(test.ids[1]))
    try test.act(1, .declare(.suit(.blue)))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.stage, .changingBet(test.ids[1]))
  }

  func testVampireAsWitchCannotTakeItselfBack() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["vampire", "Wr"], ["b8", "g2"]], rest: ["witch"])
    try test.bet([0, 1, 0])
    try test.act(1, .play("vampire"))
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.view(1).options, .exchange(give: ["Wr"], take: ["b8", "b1"]))
  }

  func testVampireOnTheWerewolfTurnsUpANewTrump() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["vampire", "Wr"], ["b8", "g2"]], rest: ["werewolf", "b10"])
    try test.act(0, .chooseTrump(.red))
    try test.bet([0, 1, 0])
    try test.act(1, .play("vampire"))
    XCTAssertEqual(test.view(0).turnedUp, "b10")
    XCTAssertEqual(test.table.game.currentRound?.trump, .blue, "The new trump counts from this trick on.")
    try test.act(2, .play("b8"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.seat(test.lastTrick?.winner), 1)
  }

  func testVampireChoosesTheNewTrumpAndThenDeclares() throws {
    var test = try table()
    try test.deal([["b1", "r5"], ["vampire", "Wr"], ["b8", "g2"]], rest: ["werewolf", "juggler"])
    try test.act(0, .chooseTrump(.red))
    try test.bet([0, 1, 0])
    try test.act(1, .play("vampire"))
    XCTAssertEqual(test.table.stage, .choosingTrump(test.ids[1]))
    try test.act(1, .chooseTrump(.green))
    XCTAssertEqual(test.table.stage, .declaring(test.ids[1]))
    try test.act(1, .declare(.suit(.green)))
    XCTAssertEqual(test.table.game.currentRound?.trump, .green)
    try test.act(2, .play("g2"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.seat(test.lastTrick?.winner), 1)
  }
}
