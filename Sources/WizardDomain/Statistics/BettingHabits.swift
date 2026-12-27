import Foundation

/// How a player usually bets and misses, learned from finalized rounds. Feeds the forecast.
///
/// With few rounds the numbers stay close to a typical player and move towards the real ones as rounds come in: every
/// value is "what happened / what a typical player would have done", with `trust` rounds of typical play mixed in.
public struct BettingHabits: Equatable, Sendable {
  public enum Outcome: Equatable, Sendable {
    case exact
    /// Takes `by` tricks more than bet.
    case tooMany(by: Int)
    /// Takes `by` tricks fewer than bet.
    case tooFew(by: Int)
  }

  public private(set) var rounds = 0
  private var hits = 0
  private var tooFew = 0
  private var betSum = 0
  private var missSum = 0
  private var typicalHits = 0.0
  private var typicalBetSum = 0.0
  private var typicalMissSum = 0.0

  /// Weight of the typical player, in rounds.
  private static let trust = 5.0

  public init() {}

  /// Learns from every finalized round of `game` that the player at `playerId` took part in.
  public mutating func learn(from game: Game, playerId: UUID) {
    for round in game.rounds where round.isFinalized {
      guard let entry = round.entries[playerId], let bet = entry.bet, let got = entry.got, round.handSize > 0
      else { continue }
      rounds += 1
      betSum += bet
      typicalBetSum += Self.typicalBet(handSize: round.handSize, playerCount: game.players.count)
      typicalHits += Self.typicalHitChance(handSize: round.handSize)
      if bet == got {
        hits += 1
      } else {
        missSum += abs(bet - got)
        typicalMissSum += Self.typicalMiss(handSize: round.handSize)
        if got < bet { tooFew += 1 }
      }
    }
  }

  // MARK: - Expectations

  public func expectedBet(handSize: Int, playerCount: Int) -> Double {
    let boldness = (Double(betSum) + Self.trust) / (typicalBetSum + Self.trust)
    return min(Double(handSize), boldness * Self.typicalBet(handSize: handSize, playerCount: playerCount))
  }

  public func likelyBet(handSize: Int, playerCount: Int) -> Int {
    Int(expectedBet(handSize: handSize, playerCount: playerCount).rounded())
  }

  /// Chance that the bet comes out exactly, 0…1.
  public func hitChance(handSize: Int) -> Double {
    let skill = (Double(hits) + Self.trust * 0.5) / (typicalHits + Self.trust * 0.5)
    return min(0.95, max(0.05, skill * Self.typicalHitChance(handSize: handSize)))
  }

  /// Tricks a missed bet is off by.
  public func expectedMiss(handSize: Int) -> Double {
    let wildness = (Double(missSum) + Self.trust) / (typicalMissSum + Self.trust)
    return min(Double(max(1, handSize)), max(1, wildness * Self.typicalMiss(handSize: handSize)))
  }

  /// The most likely way a bet of `bet` ends.
  public func likelyOutcome(bet: Int, handSize: Int) -> Outcome {
    let hit = hitChance(handSize: handSize)
    let misses = Double(rounds - hits)
    let tooFewShare = (Double(tooFew) + Self.trust / 2) / (misses + Self.trust)
    // Nobody takes fewer than zero or more than all tricks.
    let chanceTooFew = bet == 0 ? 0 : (1 - hit) * (bet == handSize ? 1 : tooFewShare)
    let chanceTooMany = bet == handSize ? 0 : (1 - hit) * (bet == 0 ? 1 : 1 - tooFewShare)
    let miss = Int(expectedMiss(handSize: handSize).rounded())
    if hit >= max(chanceTooFew, chanceTooMany) { return .exact }
    return chanceTooFew >= chanceTooMany
      ? .tooFew(by: min(miss, bet))
      : .tooMany(by: min(miss, handSize - bet))
  }

  /// Average points of a round with this bet.
  public func expectedPoints(bet: Double, handSize: Int) -> Double {
    let hit = hitChance(handSize: handSize)
    return hit * (20 + 10 * bet) - (1 - hit) * 10 * expectedMiss(handSize: handSize)
  }

  // MARK: - The typical player

  // Rough assumptions, only there to start from: bets share the tricks evenly, and the more cards are dealt, the
  // harder it is to be exact and the further off a miss is.

  private static func typicalBet(handSize: Int, playerCount: Int) -> Double {
    Double(handSize) / Double(max(1, playerCount))
  }

  private static func typicalHitChance(handSize: Int) -> Double {
    0.35 + 0.35 / Double(max(1, handSize))
  }

  private static func typicalMiss(handSize: Int) -> Double {
    1 + 0.05 * Double(max(0, handSize - 1))
  }
}
