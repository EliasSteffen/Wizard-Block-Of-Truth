import XCTest
@testable import WizardDomain

/// `GameCommand.setTrump`: a note about a round, without any effect on rules or scores.
final class TrumpTests: XCTestCase {
  private let players = TestSupport.makePlayers(3)

  private func makeGame() throws -> Game {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    return game
  }

  func testCanBeSetChangedAndRemoved() throws {
    var game = try makeGame()
    XCTAssertNil(game.currentRound?.trump)
    for trump in Trump.allCases {
      try game.apply(.setTrump(roundIndex: 0, trump: trump))
      XCTAssertEqual(game.currentRound?.trump, trump)
    }
    try game.apply(.setTrump(roundIndex: 0, trump: nil))
    XCTAssertNil(game.currentRound?.trump)
    XCTAssertThrowsError(try game.apply(.setTrump(roundIndex: 1, trump: .red))) {
      XCTAssertEqual($0 as? DomainError, .invalidRoundIndex(1))
    }
  }

  func testBelongsToOneRoundAndNeverChangesScores() throws {
    var game = try makeGame()
    try game.apply(.setTrump(roundIndex: 0, trump: .blue))
    for player in players { try game.apply(.submitBet(playerId: player.id, roundIndex: 0, bet: 0)) }
    for (player, got) in zip(players, [1, 0, 0]) {
      try game.apply(.submitGot(playerId: player.id, roundIndex: 0, got: got))
    }
    try game.apply(.finalizeCurrentRound())
    XCTAssertEqual(game.rounds[0].trump, .blue)
    XCTAssertNil(game.currentRound?.trump, "the next round starts without one")

    let totals = try game.totalPoints()
    try game.apply(.setTrump(roundIndex: 0, trump: .noTrump))
    XCTAssertEqual(try game.totalPoints(), totals)
    let entries = game.rounds[0].entries
    try game.apply(.editFinalizedRound(roundIndex: 0, entries: entries, bombPlayed: false, cloudCardPlayed: false))
    XCTAssertEqual(game.rounds[0].trump, .noTrump, "correcting values keeps it")
  }

  func testIsStoredAndOlderGamesStillOpen() throws {
    var game = try makeGame()
    let withoutTrump = try JSONEncoder().encode(game)
    XCTAssertFalse(String(decoding: withoutTrump, as: UTF8.self).contains("trump"))
    XCTAssertEqual(try JSONDecoder().decode(Game.self, from: withoutTrump), game)

    try game.apply(.setTrump(roundIndex: 0, trump: .green))
    let stored = try JSONEncoder().encode(game)
    XCTAssertEqual(try JSONDecoder().decode(Game.self, from: stored), game)
    let unknown = String(decoding: stored, as: UTF8.self).replacingOccurrences(of: "\"green\"", with: "\"purple\"")
    XCTAssertNil(try JSONDecoder().decode(Game.self, from: Data(unknown.utf8)).currentRound?.trump)

    for command in [GameCommand.setTrump(roundIndex: 0, trump: .red), .setTrump(roundIndex: 0, trump: nil)] {
      XCTAssertEqual(try JSONDecoder().decode(GameCommand.self, from: JSONEncoder().encode(command)), command)
    }
  }
}
