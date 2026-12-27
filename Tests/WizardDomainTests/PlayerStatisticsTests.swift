import XCTest
@testable import WizardDomain

final class PlayerStatisticsTests: XCTestCase {
  private let nora = UUID()
  private let max = UUID()

  /// A three-player game (Nora, Max, a guest without a profile). Each round: (bet, got) in table order.
  private func makeGame(
    name: String = "Game",
    length: GameLength = .short(rounds: 3),
    rounds: [[(Int, Int)]]
  ) throws -> Game {
    let players = [
      Player(id: UUID(), name: "Nora", profileId: nora),
      Player(id: UUID(), name: "Max", profileId: max),
      Player(id: UUID(), name: "Guest"),
    ]
    var game = try Game(id: UUID(), name: name, mode: .singlePhone, players: players, rules: GameRules(length: length))
    try game.apply(.startNewGame(startingDealer: players[0].id))
    for round in rounds {
      let index = game.currentRoundIndex
      for (player, values) in zip(players, round) {
        try game.apply(.submitBet(playerId: player.id, roundIndex: index, bet: values.0))
        try game.apply(.submitGot(playerId: player.id, roundIndex: index, got: values.1))
      }
      try game.apply(.finalizeCurrentRound())
    }
    return game
  }

  /// Nora 30 + 40 + 20 = 90, Max 20 − 10 + 50 = 60, guest 20 + 10… = varies.
  private func finishedGame() throws -> Game {
    try makeGame(rounds: [
      [(1, 1), (0, 0), (0, 0)],
      [(2, 2), (1, 0), (0, 0)],
      [(0, 0), (3, 3), (1, 0)],
    ])
  }

  func testNumbersOfAFinishedGame() throws {
    let game = try finishedGame()
    XCTAssertTrue(game.isFinished)
    let stats = PlayerStatistics(profileId: nora, games: [game])
    XCTAssertEqual(stats.games, 1)
    XCTAssertEqual(stats.finishedGames, 1)
    XCTAssertEqual(stats.wins, 1)
    XCTAssertEqual(stats.winRate, 1)
    XCTAssertEqual(stats.rounds, 3)
    XCTAssertEqual(stats.hits, 3)
    XCTAssertEqual(stats.hitRate, 1)
    XCTAssertEqual(stats.longestHitStreak, 3)
    XCTAssertEqual(stats.averageScore, 90)
    XCTAssertEqual(stats.bestScore, 90)
    XCTAssertEqual(stats.averagePlace, 1)
    XCTAssertEqual(stats.bestRound, .init(points: 40, bet: 2, handSize: 2))
    XCTAssertNil(stats.averageMiss, "no miss yet")
    XCTAssertEqual(stats.opponents, [.init(profileId: max, games: 1, ahead: 1, behind: 0)], "the guest has no profile")

    let maxStats = PlayerStatistics(profileId: max, games: [game])
    XCTAssertEqual(maxStats.wins, 0)
    XCTAssertEqual(maxStats.averagePlace, 2)
    XCTAssertEqual(maxStats.overbids, 1)
    XCTAssertEqual(maxStats.underbids, 0)
    XCTAssertEqual(maxStats.opponents.first?.behind, 1)
  }

  func testUnfinishedGamesCountForBetsButNotForWins() throws {
    let running = try makeGame(rounds: [[(1, 1), (0, 0), (0, 0)]])
    let stats = PlayerStatistics(profileId: nora, games: [running])
    XCTAssertEqual(stats.games, 1)
    XCTAssertEqual(stats.rounds, 1)
    XCTAssertEqual(stats.finishedGames, 0)
    XCTAssertEqual(stats.wins, 0)
    XCTAssertNil(stats.winRate)
    XCTAssertNil(stats.averageScore)
    XCTAssertTrue(stats.opponents.isEmpty)
  }

  func testGamesWithoutAFinalizedRoundOrWithoutTheProfileAreIgnored() throws {
    let untouched = try makeGame(rounds: [])
    XCTAssertEqual(PlayerStatistics(profileId: nora, games: [untouched]).games, 0)
    let stats = PlayerStatistics(profileId: UUID(), games: [try finishedGame()])
    XCTAssertEqual(stats.games, 0)
    XCTAssertNil(stats.hitRate)
    XCTAssertNil(stats.bestHandSize())
    XCTAssertNil(stats.tendency())
  }

  func testStreakContinuesAcrossGames() throws {
    let first = try finishedGame()
    let second = try makeGame(rounds: [
      [(0, 0), (1, 1), (0, 0)],
      [(1, 0), (0, 0), (0, 2)],
      [(0, 0), (0, 0), (3, 3)],
    ])
    let stats = PlayerStatistics(profileId: nora, games: [first, second])
    XCTAssertEqual(stats.longestHitStreak, 4)
    XCTAssertEqual(stats.results.map(\.gameId), [first.id, second.id])
    XCTAssertEqual(stats.accuracyByHandSize, [
      .init(handSize: 1, rounds: 2, hits: 2),
      .init(handSize: 2, rounds: 2, hits: 1),
      .init(handSize: 3, rounds: 2, hits: 2),
    ])
    XCTAssertEqual(stats.bestHandSize()?.handSize, 3)
    XCTAssertNil(stats.bestHandSize(minimumRounds: 3))
  }

  func testTendencyNeedsEnoughMisses() throws {
    let tooHigh: [[(Int, Int)]] = [
      [(1, 0), (0, 1), (0, 0)],
      [(2, 0), (0, 2), (0, 0)],
      [(3, 1), (0, 2), (0, 0)],
    ]
    let game = try makeGame(rounds: tooHigh)
    let stats = PlayerStatistics(profileId: nora, games: [game, game])
    XCTAssertEqual(stats.tendency(), .overbids(share: 1))
    XCTAssertEqual(try XCTUnwrap(stats.averageMiss), 5.0 / 3.0, accuracy: 0.001)
    XCTAssertNil(PlayerStatistics(profileId: nora, games: [game]).tendency())
    XCTAssertEqual(PlayerStatistics(profileId: max, games: [game, game]).tendency(), .underbids(share: 1))
  }

  func testSharedFirstPlaceCountsAsAWin() throws {
    let game = try makeGame(length: .short(rounds: 1), rounds: [[(0, 0), (0, 0), (0, 1)]])
    XCTAssertEqual(game.standings.map(\.place), [1, 1, 3])
    XCTAssertEqual(game.winners.map(\.name), ["Nora", "Max"])
    XCTAssertEqual(PlayerStatistics(profileId: nora, games: [game]).wins, 1)
    XCTAssertEqual(PlayerStatistics(profileId: max, games: [game]).wins, 1)
    XCTAssertEqual(PlayerStatistics(profileId: max, games: [game]).opponents.first, .init(profileId: nora, games: 1, ahead: 0, behind: 0))
  }

  func testHighlights() throws {
    let game = try finishedGame()
    let highlights = try XCTUnwrap(game.highlights)
    XCTAssertEqual(highlights.sharpestBets?.player.name, "Nora")
    XCTAssertEqual(highlights.sharpestBets?.hits, 3)
    XCTAssertEqual(highlights.sharpestBets?.rounds, 3)
    XCTAssertEqual(highlights.biggestRound?.player.name, "Max")
    XCTAssertEqual(highlights.biggestRound?.points, 50)
    XCTAssertEqual(highlights.biggestRound?.roundIndex, 2)
    XCTAssertNil(try makeGame(rounds: []).highlights)
  }

  func testLinkingAPlayerChangesTheStatistics() throws {
    var game = try finishedGame()
    let guest = UUID()
    XCTAssertEqual(PlayerStatistics(profileId: guest, games: [game]).games, 0)
    game.linkPlayer(game.players[2].id, toProfile: guest)
    XCTAssertEqual(PlayerStatistics(profileId: guest, games: [game]).games, 1)
    game.linkPlayer(game.players[2].id, toProfile: nil)
    XCTAssertEqual(PlayerStatistics(profileId: guest, games: [game]).games, 0)
  }
}
