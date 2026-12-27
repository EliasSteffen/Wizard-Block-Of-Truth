import Foundation

/// What one person (player profile) did across games. Computed from the stored games every time, so corrected rounds,
/// deleted games and new links are always included.
///
/// Every finalized round counts for the betting numbers. Wins, places and scores only count finished games, because a
/// game that was stopped early has no winner.
public struct PlayerStatistics: Equatable, Sendable {
  public struct HandSizeAccuracy: Equatable, Sendable, Identifiable {
    public var handSize: Int
    public var rounds: Int
    public var hits: Int

    public var id: Int { handSize }
    public var hitRate: Double { rounds == 0 ? 0 : Double(hits) / Double(rounds) }
  }

  /// Finished games against another profile.
  public struct Opponent: Equatable, Sendable, Identifiable {
    public var profileId: UUID
    public var games: Int
    /// Games with more points than the opponent.
    public var ahead: Int
    /// Games with fewer points than the opponent.
    public var behind: Int

    public var id: UUID { profileId }
  }

  /// A finished game.
  public struct Result: Equatable, Sendable, Identifiable {
    public var gameId: UUID
    public var gameName: String
    public var score: Int
    public var place: Int
    public var playerCount: Int

    public var id: UUID { gameId }
  }

  public struct BestRound: Equatable, Sendable {
    public var points: Int
    public var bet: Int
    public var handSize: Int
  }

  public enum Tendency: Equatable, Sendable {
    /// Missed bets are mostly too high. `share` of the misses, 0…1.
    case overbids(share: Double)
    case underbids(share: Double)
    case balanced
  }

  /// Games with at least one finalized round, finished or not.
  public private(set) var games = 0
  public private(set) var rounds = 0
  public private(set) var hits = 0
  /// Missed rounds with a bet above / below the tricks won.
  public private(set) var overbids = 0
  public private(set) var underbids = 0
  /// Tricks between bet and result, summed over all missed rounds.
  public private(set) var missedTricks = 0
  /// Longest run of exact bets, across game boundaries.
  public private(set) var longestHitStreak = 0
  public private(set) var bestRound: BestRound?
  /// Ascending by hand size.
  public private(set) var accuracyByHandSize: [HandSizeAccuracy] = []
  /// Finished games, oldest first.
  public private(set) var results: [Result] = []
  /// Most games together first.
  public private(set) var opponents: [Opponent] = []

  public var finishedGames: Int { results.count }
  /// Shared first places count.
  public var wins: Int { results.filter { $0.place == 1 }.count }
  public var winRate: Double? { Self.average(results.map { $0.place == 1 ? 1 : 0 }) }
  public var hitRate: Double? { rounds == 0 ? nil : Double(hits) / Double(rounds) }
  /// How many tricks a missed bet is off on average.
  public var averageMiss: Double? {
    let misses = overbids + underbids
    return misses == 0 ? nil : Double(missedTricks) / Double(misses)
  }
  public var averageScore: Double? { Self.average(results.map(\.score)) }
  public var averagePlace: Double? { Self.average(results.map(\.place)) }
  public var bestScore: Int? { results.map(\.score).max() }
  public var worstScore: Int? { results.map(\.score).min() }

  /// The hand size with the best hit rate (at least `minimumRounds` rounds; the larger hand wins a tie).
  public func bestHandSize(minimumRounds: Int = 2) -> HandSizeAccuracy? {
    accuracyByHandSize
      .filter { $0.rounds >= minimumRounds && $0.hits > 0 }
      .max { lhs, rhs in
        lhs.hitRate != rhs.hitRate ? lhs.hitRate < rhs.hitRate : lhs.handSize < rhs.handSize
      }
  }

  /// `nil` until there are enough misses to say anything.
  public func tendency(minimumMisses: Int = 5) -> Tendency? {
    let misses = overbids + underbids
    guard misses >= max(1, minimumMisses) else { return nil }
    let overShare = Double(overbids) / Double(misses)
    if overShare >= 0.6 { return .overbids(share: overShare) }
    if overShare <= 0.4 { return .underbids(share: 1 - overShare) }
    return .balanced
  }

  /// - Parameter games: oldest first (decides streaks and the order of `results`).
  public init(profileId: UUID, games: [Game]) {
    var currentStreak = 0
    var accuracy: [Int: HandSizeAccuracy] = [:]
    var opponentsById: [UUID: Opponent] = [:]

    for game in games {
      guard let player = game.players.first(where: { $0.profileId == profileId }) else { continue }
      let finalized = game.rounds.filter(\.isFinalized)
      guard !finalized.isEmpty else { continue }
      self.games += 1

      for round in finalized {
        guard let entry = round.entries[player.id],
              let bet = entry.bet,
              let got = entry.got,
              let points = try? entry.pointsDelta()
        else { continue }
        rounds += 1
        var bucket = accuracy[round.handSize] ?? HandSizeAccuracy(handSize: round.handSize, rounds: 0, hits: 0)
        bucket.rounds += 1
        if bet == got {
          hits += 1
          bucket.hits += 1
          currentStreak += 1
          longestHitStreak = max(longestHitStreak, currentStreak)
        } else {
          currentStreak = 0
          if bet > got { overbids += 1 } else { underbids += 1 }
          missedTricks += abs(bet - got)
        }
        accuracy[round.handSize] = bucket
        if bet == got, points > bestRound?.points ?? 0 {
          bestRound = BestRound(points: points, bet: bet, handSize: round.handSize)
        }
      }

      guard game.isFinished else { continue }
      let standings = game.standings
      guard let own = standings.first(where: { $0.player.id == player.id }) else { continue }
      results.append(
        Result(gameId: game.id, gameName: game.name, score: own.score, place: own.place, playerCount: standings.count)
      )
      for other in standings {
        guard let otherProfile = other.player.profileId, otherProfile != profileId else { continue }
        var opponent = opponentsById[otherProfile] ?? Opponent(profileId: otherProfile, games: 0, ahead: 0, behind: 0)
        opponent.games += 1
        if own.score > other.score { opponent.ahead += 1 }
        if own.score < other.score { opponent.behind += 1 }
        opponentsById[otherProfile] = opponent
      }
    }

    accuracyByHandSize = accuracy.values.sorted { $0.handSize < $1.handSize }
    opponents = opponentsById.values.sorted { lhs, rhs in
      if lhs.games != rhs.games { return lhs.games > rhs.games }
      if lhs.ahead != rhs.ahead { return lhs.ahead > rhs.ahead }
      return lhs.profileId.uuidString < rhs.profileId.uuidString
    }
  }

  private static func average(_ values: [Int]) -> Double? {
    values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
  }
}
