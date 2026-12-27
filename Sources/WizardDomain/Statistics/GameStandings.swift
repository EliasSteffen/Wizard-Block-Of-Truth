import Foundation

/// One player's place in a game. Players with the same score share a place.
public struct Standing: Hashable, Sendable, Identifiable {
  public var player: Player
  public var score: Int
  /// 1 = first.
  public var place: Int

  public var id: UUID { player.id }
}

extension Game {
  /// Scores from finalized rounds, best first; ties keep the table order.
  public var standings: [Standing] {
    let totals = (try? totalPoints()) ?? [:]
    let scores = players.map { totals[$0.id, default: 0] }
    return players.indices
      .sorted { lhs, rhs in
        scores[lhs] != scores[rhs] ? scores[lhs] > scores[rhs] : lhs < rhs
      }
      .map { index in
        Standing(
          player: players[index],
          score: scores[index],
          place: 1 + scores.filter { $0 > scores[index] }.count
        )
      }
  }

  /// Winners of a finished game (several with a tie), empty while it is still running.
  public var winners: [Player] {
    guard isFinished else { return [] }
    return standings.filter { $0.place == 1 }.map(\.player)
  }

  public var highlights: GameHighlights? {
    GameHighlights(game: self)
  }
}

/// Memorable numbers of a game for the final screen.
public struct GameHighlights: Hashable, Sendable {
  public struct SharpestBets: Hashable, Sendable {
    public var player: Player
    public var hits: Int
    public var rounds: Int
  }

  public struct BiggestRound: Hashable, Sendable {
    public var player: Player
    public var points: Int
    /// Zero-based.
    public var roundIndex: Int
  }

  /// The player with the most exact bets; `nil` when several share it or nobody hit.
  public var sharpestBets: SharpestBets?
  /// The most points in a single round (the earliest one when several match).
  public var biggestRound: BiggestRound?

  init?(game: Game) {
    let finalized = game.rounds.enumerated().filter { $0.element.isFinalized }
    guard !finalized.isEmpty else { return nil }

    var hits: [UUID: Int] = [:]
    for (index, round) in finalized {
      for player in game.players {
        guard let entry = round.entries[player.id], let points = try? entry.pointsDelta() else { continue }
        if entry.bet == entry.got {
          hits[player.id, default: 0] += 1
        }
        if points > biggestRound?.points ?? 0 {
          biggestRound = BiggestRound(player: player, points: points, roundIndex: index)
        }
      }
    }
    if let most = hits.values.max() {
      let sharpest = game.players.filter { hits[$0.id] == most }
      if sharpest.count == 1 {
        sharpestBets = SharpestBets(player: sharpest[0], hits: most, rounds: finalized.count)
      }
    }
  }
}
