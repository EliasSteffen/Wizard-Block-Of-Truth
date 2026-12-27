import Foundation
import XCTest
@testable import WizardDomain

final class GameForecastTests: XCTestCase {
  private let players = (1...3).map {
    Player(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0)")!, name: "P\($0)")
  }

  /// `rounds`: bet and won tricks per player.
  private func game(
    _ players: [Player],
    rounds: [[(bet: Int, got: Int)]],
    rules: GameRules = GameRules()
  ) throws -> Game {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    for round in rounds {
      let index = game.currentRoundIndex
      for (player, value) in zip(players, round) {
        try game.apply(.submitBet(playerId: player.id, roundIndex: index, bet: value.bet))
        try game.apply(.submitGot(playerId: player.id, roundIndex: index, got: value.got))
      }
      try game.apply(.finalizeCurrentRound())
    }
    return game
  }

  /// P1 always exact, P2 always bets one too many, P3 bets nothing and takes the rest.
  private func lopsidedRounds(_ count: Int) -> [[(bet: Int, got: Int)]] {
    (1...count).map { handSize in
      [(1, 1), (min(handSize, 1), 0), (0, handSize - 1)]
    }
  }

  func testATypicalPlayerBetsAnEvenShare() {
    let habits = BettingHabits()
    XCTAssertEqual(habits.likelyBet(handSize: 9, playerCount: 3), 3)
    XCTAssertEqual(habits.likelyBet(handSize: 1, playerCount: 6), 0)
    XCTAssertGreaterThan(habits.hitChance(handSize: 1), habits.hitChance(handSize: 10))
    XCTAssertEqual(habits.likelyOutcome(bet: 3, handSize: 9), .exact)
  }

  func testHabitsFollowThePlayer() throws {
    let game = try game(players, rounds: lopsidedRounds(8))
    var exact = BettingHabits()
    exact.learn(from: game, playerId: players[0].id)
    var optimist = BettingHabits()
    optimist.learn(from: game, playerId: players[1].id)
    var pessimist = BettingHabits()
    pessimist.learn(from: game, playerId: players[2].id)

    XCTAssertEqual(exact.rounds, 8)
    XCTAssertEqual(exact.likelyOutcome(bet: 1, handSize: 9), .exact)
    XCTAssertEqual(optimist.likelyOutcome(bet: 2, handSize: 9), .tooFew(by: 1))
    guard case .tooMany(let by) = pessimist.likelyOutcome(bet: 0, handSize: 9) else {
      return XCTFail("takes more than bet")
    }
    XCTAssertGreaterThan(by, 1)
    XCTAssertLessThan(
      pessimist.expectedBet(handSize: 9, playerCount: 3),
      BettingHabits().expectedBet(handSize: 9, playerCount: 3)
    )
  }

  func testOutcomesStayPossible() throws {
    var habits = BettingHabits()
    habits.learn(from: try game(players, rounds: lopsidedRounds(8)), playerId: players[1].id)
    for handSize in 1...20 {
      for bet in 0...handSize {
        switch habits.likelyOutcome(bet: bet, handSize: handSize) {
        case .exact:
          break
        case .tooFew(let by):
          XCTAssertTrue((1...bet).contains(by))
        case .tooMany(let by):
          XCTAssertTrue((1...(handSize - bet)).contains(by))
        }
      }
    }
  }

  func testForecastNeedsSomethingToGoOn() throws {
    XCTAssertNil(GameForecast(game: try game(players, rounds: lopsidedRounds(2))))
    let forecast = try XCTUnwrap(GameForecast(game: try game(players, rounds: lopsidedRounds(3))))
    XCTAssertEqual(forecast.favorite?.player, players[0])
    XCTAssertEqual(forecast.players.map(\.place), [1, 2, 3])
    XCTAssertTrue(forecast.players.allSatisfy { $0.finalScore % 10 == 0 && !$0.isBetPlaced })
    let final = try game(players, rounds: lopsidedRounds(3), rules: GameRules(length: .short(rounds: 3)))
    XCTAssertNil(GameForecast(game: final), "over")
  }

  func testOtherGamesCountForProfiles() throws {
    let profiles = players.map { Player(id: $0.id, name: $0.name, profileId: UUID()) }
    let past = try game(profiles, rounds: lopsidedRounds(8))
    let sameSeatsAgain = profiles.map { Player(id: UUID(), name: $0.name, profileId: $0.profileId) }
    let fresh = try game(sameSeatsAgain, rounds: [])
    XCTAssertNil(GameForecast(game: fresh))
    XCTAssertEqual(GameForecast(game: fresh, history: [past])?.favorite?.player.name, "P1")
    XCTAssertNil(GameForecast(game: try game(players, rounds: []), history: [past]), "guests have no history")
  }

  func testPlacedBetsAreOnlyUsedWhenEveryoneMaySeeThem() throws {
    for (bidding, isVisible) in [(BiddingStyle.open, true), (.hidden, false), (.secret, false)] {
      var game = try game(players, rounds: lopsidedRounds(3), rules: GameRules(bidding: bidding))
      try game.apply(.submitBet(playerId: players[2].id, roundIndex: 3, bet: 4))
      let forecast = try XCTUnwrap(GameForecast(game: game)?.players.first { $0.id == players[2].id })
      XCTAssertEqual(forecast.isBetPlaced, isVisible, bidding.rawValue)
      XCTAssertEqual(forecast.bet == 4, isVisible, bidding.rawValue)
    }
  }

  func testHalftimeFavorite() throws {
    let rules = GameRules(length: .short(rounds: 6))
    let finished = try game(players, rounds: lopsidedRounds(6), rules: rules)
    XCTAssertEqual(GameForecast.halftimeFavorite(of: finished), players[0])
    XCTAssertNil(GameForecast.halftimeFavorite(of: try game(players, rounds: lopsidedRounds(5), rules: rules)))
  }
}
