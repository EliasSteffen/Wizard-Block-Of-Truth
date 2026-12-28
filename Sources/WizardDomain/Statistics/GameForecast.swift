import Foundation

/// A light-hearted guess at how a running game ends, from the betting habits of its players.
public struct GameForecast: Equatable, Sendable {
  public struct PlayerForecast: Equatable, Sendable, Identifiable {
    public var player: Player
    /// The bet of the open round: the real one once everybody may see it, else the likely one.
    public var bet: Int
    public var isBetPlaced: Bool
    /// How that bet probably ends.
    public var outcome: BettingHabits.Outcome
    /// Expected score at the end of the game, rounded to 10 like every score.
    public var finalScore: Int
    /// Expected place, 1 = first; players with the same `finalScore` share a place.
    public var place: Int

    public var id: UUID { player.id }
  }

  /// Expected order at the end, best first.
  public private(set) var players: [PlayerForecast]

  /// The expected winner; `nil` when several share the lead.
  public var favorite: PlayerForecast? {
    let leaders = players.filter { $0.place == 1 }
    return leaders.count == 1 ? leaders[0] : nil
  }

  /// - Parameters:
  ///   - history: other games, see `Game.seat(of:)` for whose rounds count.
  ///   - minimumRounds: rounds that have to be known per player on average before there is a forecast.
  /// - Returns: `nil` when the game is over, not started, or too little is known.
  public init?(game: Game, history: [Game] = [], minimumRounds: Int = 3) {
    guard !game.isFinished, let round = game.currentRound, !game.players.isEmpty else { return nil }

    var habits: [UUID: BettingHabits] = [:]
    for player in game.players {
      var playerHabits = BettingHabits()
      playerHabits.learn(from: game, playerId: player.id)
      for other in history where other.id != game.id {
        guard let seat = other.seat(of: player) else { continue }
        playerHabits.learn(from: other, playerId: seat.id)
      }
      habits[player.id] = playerHabits
    }
    let knownRounds = habits.values.reduce(0) { $0 + $1.rounds }
    guard knownRounds >= minimumRounds * game.players.count else { return nil }

    let playerCount = game.players.count
    let index = game.currentRoundIndex
    let areBetsRevealed = game.areBetsRevealed(inRoundAt: index)
    let laterHandSizes = game.plannedHandSizes.dropFirst(index + 1)

    var forecasts = game.standings.map { standing -> PlayerForecast in
      let playerHabits = habits[standing.player.id] ?? BettingHabits()
      let placedBet = areBetsRevealed ? round.entries[standing.player.id]?.bet : nil
      let bet = placedBet ?? playerHabits.likelyBet(handSize: round.handSize, playerCount: playerCount)
      var expected = Double(standing.score)
      if !round.isFinalized {
        expected += playerHabits.expectedPoints(bet: Double(bet), handSize: round.handSize)
      }
      for handSize in laterHandSizes {
        let laterBet = playerHabits.expectedBet(handSize: handSize, playerCount: playerCount)
        expected += playerHabits.expectedPoints(bet: laterBet, handSize: handSize)
      }
      return PlayerForecast(
        player: standing.player,
        bet: bet,
        isBetPlaced: placedBet != nil,
        outcome: playerHabits.likelyOutcome(bet: bet, handSize: round.handSize),
        finalScore: Int((expected / 10).rounded()) * 10,
        place: 0
      )
    }
    let scores = forecasts.map(\.finalScore)
    for position in forecasts.indices {
      forecasts[position].place = 1 + scores.filter { $0 > scores[position] }.count
    }
    // Stable: with equal expectations the current order decides.
    players = forecasts.enumerated()
      .sorted { lhs, rhs in
        lhs.element.place != rhs.element.place ? lhs.element.place < rhs.element.place : lhs.offset < rhs.offset
      }
      .map(\.element)
  }

  /// Who looked like the winner halfway through a finished game; `nil` when there was no single favorite or the game
  /// is too short to tell.
  public static func halftimeFavorite(of game: Game, history: [Game] = []) -> Player? {
    guard game.isFinished else { return nil }
    let half = game.rounds.count / 2
    guard half >= 1 else { return nil }
    var earlier = game
    earlier.rounds = Array(game.rounds.prefix(half + 1))
    earlier.rounds[half].isFinalized = false
    earlier.rounds[half].entries = earlier.rounds[half].entries.mapValues { _ in RoundEntry() }
    earlier.currentRoundIndex = half
    return GameForecast(game: earlier, history: history)?.favorite?.player
  }
}

extension Game {
  /// Where `player` of another game sat in this one. A profile decides alone: its games are the ones linked to it.
  /// Someone without a profile is found by name.
  public func seat(of player: Player) -> Player? {
    if let profileId = player.profileId {
      return players.first { $0.profileId == profileId }
    }
    func normalized(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    let name = normalized(player.name)
    guard !name.isEmpty, !PlayerNaming.isPlaceholderName(player.name) else { return nil }
    return players.first { normalized($0.name) == name }
  }
}
