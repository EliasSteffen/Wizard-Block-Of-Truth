import XCTest
@testable import WizardDomain

/// `GameCommand.arrangeTable`: another dealer or seating order while a round is open.
final class ArrangeTableTests: XCTestCase {
  private let players = TestSupport.makePlayers(4)
  private var ids: [UUID] { players.map(\.id) }

  private func makeGame(rules: GameRules = GameRules()) throws -> Game {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: ids[0]))
    return game
  }

  private func finishRound(_ game: inout Game, bets: [Int], got: [Int]) throws {
    let index = game.currentRoundIndex
    for (id, bet) in zip(ids, bets) { try game.apply(.submitBet(playerId: id, roundIndex: index, bet: bet)) }
    for (id, got) in zip(ids, got) { try game.apply(.submitGot(playerId: id, roundIndex: index, got: got)) }
    try game.apply(.finalizeCurrentRound())
  }

  func testNewOrderAndDealerApplyFromTheOpenRound() throws {
    var game = try makeGame()
    try finishRound(&game, bets: [0, 0, 0, 0], got: [1, 0, 0, 0])
    let totals = try game.totalPoints()
    try game.apply(.submitBet(playerId: ids[2], roundIndex: 1, bet: 2))

    let order = [ids[3], ids[1], ids[0], ids[2]]
    try game.apply(.arrangeTable(playerOrder: order, dealer: ids[0]))

    XCTAssertEqual(game.players.map(\.id), order)
    XCTAssertEqual(game.players.map(\.name), ["P4", "P2", "P1", "P3"])
    XCTAssertEqual(game.currentRound?.dealer, ids[0])
    XCTAssertEqual(game.rounds[0].dealer, ids[0], "finished rounds keep their dealer")
    XCTAssertEqual(game.rounds[1].entries[ids[2]]?.bet, 2, "values stay")
    XCTAssertEqual(try game.totalPoints(), totals)
    let round = try XCTUnwrap(game.currentRound)
    XCTAssertEqual(game.playersInBettingOrder(for: round).map(\.id), [ids[2], ids[3], ids[1], ids[0]])

    try finishRound(&game, bets: [0, 0, 0, 0], got: [2, 0, 0, 0])
    XCTAssertEqual(game.currentRound?.dealer, ids[2], "the next dealer follows the new order")
  }

  func testWorksInTheFirstRound() throws {
    var game = try makeGame()
    try game.apply(.arrangeTable(playerOrder: ids, dealer: ids[3]))
    XCTAssertEqual(game.currentRound?.dealer, ids[3])
    XCTAssertEqual(game.players, players)
  }

  func testRejectsWrongTables() throws {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players, rules: GameRules())
    XCTAssertThrowsError(try game.apply(.arrangeTable(playerOrder: ids, dealer: ids[0]))) {
      XCTAssertEqual($0 as? DomainError, .invalidRoundIndex(0), "no round yet")
    }
    try game.apply(.startNewGame(startingDealer: ids[0]))
    let started = game
    for order in [Array(ids.dropLast()), ids + [ids[0]], [ids[0], ids[0], ids[1], ids[2]], ids.dropLast() + [UUID()]] {
      XCTAssertThrowsError(try game.apply(.arrangeTable(playerOrder: order, dealer: ids[0]))) {
        XCTAssertEqual($0 as? DomainError, .entriesDoNotMatchPlayers)
      }
    }
    let stranger = UUID()
    XCTAssertThrowsError(try game.apply(.arrangeTable(playerOrder: ids, dealer: stranger))) {
      XCTAssertEqual($0 as? DomainError, .unknownPlayerId(stranger))
    }
    XCTAssertEqual(game, started)
  }

  func testRejectedOnceTheGameIsOver() throws {
    var game = try makeGame(rules: GameRules(length: .short(rounds: 1)))
    while !game.isFinished {
      let handSize = try XCTUnwrap(game.currentRound).handSize
      try finishRound(&game, bets: [0, 0, 0, 0], got: [handSize, 0, 0, 0])
    }
    XCTAssertThrowsError(try game.apply(.arrangeTable(playerOrder: ids, dealer: ids[1]))) {
      XCTAssertEqual($0 as? DomainError, .roundAlreadyFinalized)
    }
  }

  /// Canadian rule: with every bet in, someone who leads alone and evened the bets out cannot become the dealer.
  func testCanadianRuleStillHoldsForTheNewDealer() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try makeGame(rules: rules)
    try finishRound(&game, bets: [0, 0, 1, 0], got: [0, 0, 1, 0])
    XCTAssertEqual(game.soleLeader(beforeRoundAt: 1), ids[2])
    for (id, bet) in zip(ids, [0, 0, 1, 1]) { try game.apply(.submitBet(playerId: id, roundIndex: 1, bet: bet)) }
    XCTAssertThrowsError(try game.apply(.arrangeTable(playerOrder: ids, dealer: ids[2]))) {
      XCTAssertEqual($0 as? DomainError, .constraintNotSatisfied(.game(.leadingDealerMayNotEvenBets)))
    }
    XCTAssertEqual(game.currentRound?.dealer, ids[1])
    XCTAssertNoThrow(try game.apply(.arrangeTable(playerOrder: ids.reversed(), dealer: ids[3])))
  }
}
