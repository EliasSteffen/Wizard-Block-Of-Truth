import Foundation
import WizardDomain
import XCTest
@testable import WizardCardPlay

final class CardTableTests: XCTestCase {
  // MARK: - Dealing and trump

  func testOnlyTheDealerDeals() throws {
    var test = try TestTable()
    XCTAssertEqual(test.table.stage, .readyToDeal(dealer: test.ids[0]))
    assertThrows(.notYourTurn) { try test.act(1, .deal) }
    try test.act(0, .deal)
    for seat in 0..<3 { XCTAssertEqual(test.hand(seat).count, 1) }
    assertThrows(.notYourTurn) { try test.act(0, .deal) }
  }

  func testTurnedUpNumberSetsTrump() throws {
    var test = try TestTable()
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    XCTAssertEqual(test.view(0).trump, .green)
    XCTAssertEqual(test.table.game.currentRound?.trump, .green)
    XCTAssertEqual(test.table.stage, .bidding(waitingFor: [test.ids[1]]))
  }

  func testTurnedUpJesterMeansNoTrump() throws {
    var test = try TestTable()
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["Jg"])
    XCTAssertEqual(test.view(0).trump, .noTrump)
  }

  func testNoCardLeftMeansNoTrump() throws {
    var test = try TestTable.atRound(handSize: 20)
    try test.act(0, .deal)
    XCTAssertNil(test.view(0).turnedUp)
    XCTAssertEqual(test.view(0).trump, .noTrump)
  }

  func testDealerPicksTrumpForAWizard() throws {
    var test = try TestTable()
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["Wg"])
    XCTAssertEqual(test.table.stage, .choosingTrump(test.ids[0]))
    XCTAssertNil(test.table.game.currentRound?.trump)
    XCTAssertEqual(test.view(0).hand, ["b1"], "The dealer may look at the cards first.")
    assertThrows(.notYourTurn) { try test.act(1, .chooseTrump(.red)) }
    assertThrows(.notAllowed) { try test.act(0, .chooseTrump(.noTrump)) }
    try test.act(0, .chooseTrump(.red))
    XCTAssertEqual(test.table.game.currentRound?.trump, .red)
    XCTAssertEqual(test.table.stage, .bidding(waitingFor: [test.ids[1]]))
  }

  // MARK: - Betting

  func testOpenBidsGoAroundFromLeftOfTheDealer() throws {
    var test = try TestTable()
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    assertThrows(.notYourTurn) { try test.act(0, .bet(0)) }
    assertThrows(.notAllowed) { try test.act(1, .bet(2)) }
    try test.act(1, .bet(1))
    assertThrows(.notYourTurn) { try test.act(1, .bet(0)) }
    try test.act(2, .bet(0))
    try test.act(0, .bet(0))
    XCTAssertEqual(test.table.stage, .playing(test.ids[1]), "The first bidder leads.")
  }

  func testPlusMinusOneForbidsTheLastBet() throws {
    var test = try TestTable(rules: GameRules(gameConstraints: [.betSumNotEqualHandSize]))
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    try test.act(1, .bet(1))
    try test.act(2, .bet(0))
    XCTAssertEqual(test.view(0).options, .bet([1]))
    assertThrows(.notAllowed) { try test.act(0, .bet(0)) }
  }

  func testHiddenBidsComeInAnyOrder() throws {
    var test = try TestTable(rules: GameRules(bidding: .hidden))
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    XCTAssertEqual(test.table.stage, .bidding(waitingFor: [test.ids[1], test.ids[2], test.ids[0]]))
    try test.act(0, .bet(1))
    XCTAssertNil(test.view(1).round?.entries[test.ids[0]]?.bet)
    XCTAssertEqual(test.view(1).seats[test.ids[0]]?.hasBet, true)
    XCTAssertEqual(test.view(0).round?.entries[test.ids[0]]?.bet, 1)
    try test.act(2, .bet(0))
    try test.act(1, .bet(0))
    XCTAssertEqual(test.view(1).round?.entries[test.ids[0]]?.bet, 1, "All bets are revealed together.")
  }

  func testSecretBidsStaySecretUntilTheRoundIsOver() throws {
    var test = try TestTable(rules: GameRules(bidding: .secret))
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    try test.bet([1, 0, 0])
    XCTAssertNil(test.view(1).round?.entries[test.ids[0]]?.bet)
    try test.act(1, .play("b2"))
    try test.act(2, .play("b3"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.view(1).round?.entries[test.ids[0]]?.bet, 1)
  }

  // MARK: - Playing

  func testARoundFromDealToScore() throws {
    var test = try TestTable.atRound(handSize: 2)
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["b13", "g2"]], rest: ["r9"])
    try test.bet([1, 1, 0])

    assertThrows(.notYourTurn) { try test.act(0, .play("b1")) }
    assertThrows(.cardNotInHand) { try test.act(1, .play("b1")) }
    try test.act(1, .play("b9"))
    assertThrows(.mustFollowSuit) { try test.act(2, .play("g2")) }
    try test.act(2, .play("b13"))
    try test.act(0, .play("b1"))

    XCTAssertEqual(test.seat(test.lastTrick?.winner), 2)
    XCTAssertEqual(test.table.stage, .playing(test.ids[2]), "The winner leads.")
    XCTAssertEqual(test.view(0).lastTrick?.trick.plays.map(\.card), ["b9", "b13", "b1"])
    try test.act(2, .play("g2"))
    try test.act(0, .play("r5"))
    try test.act(1, .play("Wr"))

    let round = test.table.game.rounds[0]
    XCTAssertTrue(round.isFinalized)
    XCTAssertEqual(test.ids.map { round.entries[$0]?.got }, [0, 1, 1])
    XCTAssertEqual(try test.table.game.totalPoints()[test.ids[1]], 30)
    XCTAssertEqual(test.table.stage, .readyToDeal(dealer: test.ids[1]))
    XCTAssertEqual(test.view(0).roundIndex, 0, "The finished round stays on the table.")
    XCTAssertEqual(test.view(0).lastTrick?.trick.plays.last?.card, "Wr")
  }

  func testARefusedActionChangesNothing() throws {
    var test = try TestTable.atRound(handSize: 2)
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["b13", "g2"]], rest: ["r9"])
    let before = test.table
    XCTAssertThrowsError(try test.act(1, .bet(7)))
    XCTAssertThrowsError(try test.table.apply(.bet(0), by: UUID(), shuffler: SystemShuffler()))
    XCTAssertEqual(test.table, before)
  }

  func testMomentMovesWithTheTricks() throws {
    var test = try TestTable.atRound(handSize: 2)
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["b13", "g2"]], rest: ["r9"])
    try test.bet([0, 0, 0])
    XCTAssertEqual(test.table.moment, TableMoment(round: 0, trick: 0))
    try test.act(1, .play("b9"))
    try test.act(2, .play("b13"))
    try test.act(0, .play("b1"))
    XCTAssertEqual(test.table.moment, TableMoment(round: 0, trick: 1))
  }

  // MARK: - Foresight

  func testForesightHidesTheOwnCardAndPlaysByItself() throws {
    var test = try TestTable(rules: GameRules(foresight: true))
    try test.deal([["b1"], ["b2"], ["b3"]], rest: ["g9"])
    let view = test.view(0)
    XCTAssertEqual(view.hand, [])
    XCTAssertEqual(view.seats[test.ids[0]]?.cardCount, 1)
    XCTAssertEqual(view.seats[test.ids[0]]?.openCards, [])
    XCTAssertEqual(view.seats[test.ids[1]]?.openCards, ["b2"])
    try test.bet([0, 0, 1])
    XCTAssertTrue(test.table.game.rounds[0].isFinalized)
    XCTAssertEqual(test.seat(test.lastTrick?.winner), 2)
  }

  // MARK: - Continuing a stored game

  func testAStoredDealContinues() throws {
    var test = try TestTable.atRound(handSize: 2)
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["b13", "g2"]], rest: ["r9"])
    try test.bet([1, 1, 0])
    try test.act(1, .play("b9"))
    let data = try JSONEncoder().encode(XCTUnwrap(test.table.deal))
    let restored = try CardTable(game: test.table.game, deal: JSONDecoder().decode(Deal.self, from: data))
    XCTAssertEqual(restored, test.table)
  }

  func testWithoutItsDealTheRoundStartsAgain() throws {
    var test = try TestTable.atRound(handSize: 2)
    try test.deal([["b1", "r5"], ["b9", "Wr"], ["b13", "g2"]], rest: ["r9"])
    let early = test.table.deal
    try test.bet([1, 1, 0])
    for deal in [nil, early] {
      let restored = try CardTable(game: test.table.game, deal: deal)
      XCTAssertEqual(restored.stage, .readyToDeal(dealer: test.ids[0]))
      XCTAssertNil(restored.game.currentRound?.trump)
      XCTAssertTrue(restored.game.currentRound!.entries.values.allSatisfy { $0.bet == nil })
    }
  }
}
