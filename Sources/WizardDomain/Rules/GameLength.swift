import Foundation

/// How many rounds a game has and how many cards are dealt in each of them.
public enum GameLength: Hashable, Sendable {
  /// 1, 2, 3 … cards until the deck is used up (60 cards: 20 / 15 / 12 / 10 rounds for 3 / 4 / 5 / 6 players).
  case classic
  /// Ten rounds with the hand sizes of the Amigo tournament rules.
  case tournament
  /// "Wizard Maximus": five rounds, the whole deck is dealt every time.
  case maximus
  /// The first `rounds` rounds of a classic game.
  case short(rounds: Int)

  public static let defaultShortRounds = 5
  public static let minimumShortRounds = 3

  /// Rounds of a classic game. Two players are capped at 20 like three.
  public static func classicRounds(playerCount: Int) -> Int {
    switch playerCount {
    case 2, 3:
      return 20
    case 4:
      return 15
    case 5:
      return 12
    case 6:
      return 10
    default:
      return Rules.maxHandSize(deckSize: 60, playerCount: playerCount)
    }
  }

  /// Hand size of every round, in order.
  public func handSizes(playerCount: Int) -> [Int] {
    let classic = Self.classicRounds(playerCount: playerCount)
    guard classic > 0 else { return [] }
    switch self {
    case .classic:
      return Array(1...classic)
    case .tournament:
      switch playerCount {
      case 2, 3:
        // The tournament rules start at three players; two play the same ladder.
        return Array(stride(from: 2, through: 20, by: 2))
      case 4:
        return [1, 3, 5, 7, 9, 11, 12, 13, 14, 15]
      case 5:
        return [2, 4, 5, 6, 7, 8, 9, 10, 11, 12]
      default:
        return Array(1...min(10, classic))
      }
    case .maximus:
      return Array(repeating: classic, count: 5)
    case .short(let rounds):
      return Array(1...min(max(1, rounds), classic))
    }
  }
}

extension GameLength: Codable {
  private enum CodingKeys: String, CodingKey {
    case kind
    case rounds
  }

  private enum Kind: String, Codable {
    case classic
    case tournament
    case maximus
    case short
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .classic:
      self = .classic
    case .tournament:
      self = .tournament
    case .maximus:
      self = .maximus
    case .short:
      self = .short(rounds: try container.decodeIfPresent(Int.self, forKey: .rounds) ?? Self.defaultShortRounds)
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .classic:
      try container.encode(Kind.classic, forKey: .kind)
    case .tournament:
      try container.encode(Kind.tournament, forKey: .kind)
    case .maximus:
      try container.encode(Kind.maximus, forKey: .kind)
    case .short(let rounds):
      try container.encode(Kind.short, forKey: .kind)
      try container.encode(rounds, forKey: .rounds)
    }
  }
}
