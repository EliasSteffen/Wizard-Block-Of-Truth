import Foundation
import XCTest
@testable import WizardApp
@testable import WizardDomain

final class ValueEntryFlowTests: XCTestCase {
  private let players = (1...3).map {
    Player(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0)")!, name: "P\($0)")
  }
  private var ids: [UUID] { players.map(\.id) }

  /// Round 1 with one card, or a Maximus round with 20 cards.
  private func game(_ rules: GameRules = GameRules(gameConstraints: [.betSumNotEqualHandSize])) throws -> Game {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: players[2].id))
    return game
  }

  private func save(_ flow: ValueEntryFlow, to game: inout Game) throws {
    for command in flow.commands { try game.apply(command) }
  }

  func testEnteringMovesThroughThePlayers() throws {
    var flow = try XCTUnwrap(ValueEntryFlow(kind: .bets, game: game(), playerIDs: ids))
    XCTAssertEqual(flow.selectedPlayerID, ids[0])
    XCTAssertFalse(flow.hasChanges)
    flow.enter(1)
    XCTAssertEqual(flow.selectedPlayerID, ids[1])
    XCTAssertNil(flow.forbiddenValue)
    flow.enter(0)
    XCTAssertEqual(flow.selectedPlayerID, ids[2])
    XCTAssertEqual(flow.forbiddenValue, 0)
    flow.enter(0)
    XCTAssertNil(flow.value(for: ids[2]), "the forbidden number is not accepted")
    flow.enter(2)
    XCTAssertNil(flow.value(for: ids[2]), "more than the hand size is not accepted")
    XCTAssertFalse(flow.canSave)
    flow.enter(1)
    XCTAssertTrue(flow.canSave)
    XCTAssertEqual(flow.total, 2)
    XCTAssertEqual(flow.selectedPlayerID, ids[2], "stays when everyone has a value")
  }

  func testChangingAnEarlierBetCanBreakTheRule() throws {
    var flow = try XCTUnwrap(ValueEntryFlow(kind: .bets, game: game(), playerIDs: ids))
    flow.enter(1)
    flow.enter(1)
    flow.enter(0)
    XCTAssertTrue(flow.canSave)
    flow.select(ids[0])
    XCTAssertEqual(flow.forbiddenValue, 0)
    XCTAssertNil(flow.violation)
  }

  func testUndoGoesBackToTheLastPlayer() throws {
    var flow = try XCTUnwrap(ValueEntryFlow(kind: .bets, game: game(), playerIDs: ids))
    XCTAssertFalse(flow.canUndo)
    flow.enter(1)
    flow.enter(1)
    flow.undo()
    XCTAssertEqual(flow.selectedPlayerID, ids[1])
    XCTAssertNil(flow.value(for: ids[1]))
    XCTAssertEqual(flow.value(for: ids[0]), 1)
    flow.undo()
    XCTAssertFalse(flow.canUndo)
    XCTAssertFalse(flow.hasChanges)
  }

  func testWonTricksHaveToAddUp() throws {
    var game = try game(GameRules(length: .maximus, specialCards: [.bomb]))
    for id in ids { try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: 5)) }
    var flow = try XCTUnwrap(ValueEntryFlow(kind: .wonTricks, game: game, playerIDs: ids))
    flow.enter(8)
    XCTAssertNil(flow.remainingTricks)
    flow.enter(5)
    XCTAssertEqual(flow.remainingTricks, 7)
    flow.enter(6)
    XCTAssertEqual(flow.violation, .round(.gotSumEqualsHandSize))
    XCTAssertFalse(flow.canSave)
    flow.bombPlayed = true
    XCTAssertEqual(flow.target, 19)
    XCTAssertTrue(flow.canSave)
    XCTAssertEqual(flow.commands.first, .setBombPlayed(roundIndex: 0, played: true))
    try save(flow, to: &game)
    XCTAssertNoThrow(try game.apply(.finalizeCurrentRound()))
  }

  func testSavingTheTricksFinishesTheRound() throws {
    var game = try game(GameRules(specialCards: [.bomb]))
    var bets = try XCTUnwrap(ValueEntryFlow(kind: .bets, game: game, playerIDs: ids))
    for value in [1, 1, 0] { bets.enter(value) }
    XCTAssertFalse(bets.finishesRound)
    XCTAssertEqual(bets.commandsToSave, bets.commands)
    for command in bets.commandsToSave { try game.apply(command) }

    var flow = try XCTUnwrap(ValueEntryFlow(kind: .wonTricks, game: game, playerIDs: ids))
    flow.enter(0)
    flow.enter(0)
    XCTAssertFalse(flow.finishesRound, "a value is missing")
    flow.enter(0)
    XCTAssertFalse(flow.finishesRound, "the trick is missing")
    flow.bombPlayed = true
    XCTAssertTrue(flow.finishesRound)
    XCTAssertEqual(flow.commandsToSave.last, .finalizeCurrentRound(roundConstraints: [.gotSumEqualsHandSizeMinusOne]))
    for command in flow.commandsToSave { try game.apply(command) }
    XCTAssertTrue(game.rounds[0].isFinalized)
    XCTAssertTrue(game.rounds[0].bombPlayed)
    XCTAssertEqual(game.currentRoundIndex, 1)
  }

  func testHostFinishesTheRoundOnlyWithEveryonesTricks() throws {
    var game = try game(GameRules(length: .maximus))
    for id in ids { try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: 5)) }
    try game.apply(.submitGot(playerId: ids[1], roundIndex: 0, got: 9))
    var flow = try XCTUnwrap(
      ValueEntryFlow(kind: .wonTricks, game: game, playerIDs: [ids[0]], requiresTrickSum: false)
    )
    flow.enter(3)
    XCTAssertFalse(flow.finishesRound, "a guest is missing")
    try game.apply(.submitGot(playerId: ids[2], roundIndex: 0, got: 7))
    XCTAssertTrue(flow.refresh(from: game))
    XCTAssertTrue(flow.canSave)
    XCTAssertFalse(flow.finishesRound, "19 of 20 tricks")
    XCTAssertEqual(flow.commandsToSave, flow.commands)
    flow.enter(4)
    XCTAssertTrue(flow.finishesRound)
    for command in flow.commandsToSave { try game.apply(command) }
    XCTAssertTrue(game.rounds[0].isFinalized)
  }

  func testWonTricksShowUpOnTheScoreboardOnceTheyMatter() throws {
    var game = try game()
    XCTAssertFalse(game.rounds[0].showsWonTricks(isEditable: true), "bets are missing")
    for id in ids { try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: 1)) }
    XCTAssertFalse(game.rounds[0].showsWonTricks(isEditable: false))
    XCTAssertTrue(game.rounds[0].showsWonTricks(isEditable: true), "the host enters for guests")
    try game.apply(.submitGot(playerId: ids[0], roundIndex: 0, got: 1))
    XCTAssertTrue(game.rounds[0].showsWonTricks(isEditable: false))
  }

  func testHostSavesPartialTricksWithoutTheSum() throws {
    var game = try game(GameRules(length: .maximus))
    for id in ids { try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: 5)) }
    var flow = try XCTUnwrap(
      ValueEntryFlow(kind: .wonTricks, game: game, playerIDs: [ids[0]], requiresTrickSum: false)
    )
    flow.enter(3)
    XCTAssertTrue(flow.canSave)
    XCTAssertEqual(flow.commands, [.submitGot(playerId: ids[0], roundIndex: 0, got: 3)])

    // Meanwhile a guest sends a value: it shows up, the own entry stays.
    try game.apply(.submitGot(playerId: ids[1], roundIndex: 0, got: 9))
    XCTAssertTrue(flow.refresh(from: game))
    XCTAssertEqual(flow.total, 12)
    XCTAssertEqual(flow.value(for: ids[0]), 3)
    XCTAssertEqual(flow.commands.count, 1)

    try game.apply(.submitGot(playerId: ids[0], roundIndex: 0, got: 3))
    XCTAssertTrue(flow.refresh(from: game))
    XCTAssertFalse(flow.hasChanges, "already stored")
    try game.apply(.submitGot(playerId: ids[2], roundIndex: 0, got: 8))
    try game.apply(.finalizeCurrentRound())
    XCTAssertFalse(flow.refresh(from: game), "the round is over")
  }

  func testLeadingDealerRule() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try game(rules)
    // P1 leads after round 1 and deals round 2.
    for (id, value) in zip(ids, [1, 0, 0]) {
      try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: value))
      try game.apply(.submitGot(playerId: id, roundIndex: 0, got: value))
    }
    try game.apply(.finalizeCurrentRound())
    let order = game.playersInBettingOrder(for: try XCTUnwrap(game.currentRound)).map(\.id)
    XCTAssertEqual(order.last, ids[0])
    var flow = try XCTUnwrap(ValueEntryFlow(kind: .bets, game: game, playerIDs: order))
    flow.enter(1)
    flow.enter(0)
    XCTAssertEqual(flow.forbiddenValue, 1)
    flow.enter(2)
    XCTAssertTrue(flow.canSave)
    // Another player's later change makes it even: that is still the dealer's problem to solve.
    flow.select(order[0])
    XCTAssertNil(flow.forbiddenValue)
    flow.enter(0)
    XCTAssertEqual(flow.violation, .game(.leadingDealerMayNotEvenBets))
    XCTAssertFalse(flow.canSave)
  }
}
