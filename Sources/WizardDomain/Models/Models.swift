import Foundation

public enum GameMode: String, Codable, Sendable {
  case singlePhone
  case multiPhone
  /// Played with cards on the phones, without a real deck.
  case cardPlay

  /// How many can play. A score sheet also takes two, the cards are made for three and more.
  public var playerCounts: ClosedRange<Int> {
    self == .cardPlay ? 3...6 : 2...6
  }
}

public struct Player: Hashable, Codable, Sendable {
  /// The seat in this game (not the person: see `profileId`).
  public var id: UUID
  public var name: String
  /// The player profile (a known person across games) sitting here; `nil` for a one-off name. Profiles live on the
  /// device that created the game, so other devices treat unknown ids like `nil`.
  public var profileId: UUID?
  /// The computer plays this seat (only with cards on the phones).
  public var isComputer: Bool

  public init(id: UUID, name: String, profileId: UUID? = nil, isComputer: Bool = false) {
    self.id = id
    self.name = name
    self.profileId = profileId
    self.isComputer = isComputer
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, profileId, isComputer
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(UUID.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    profileId = try container.decodeIfPresent(UUID.self, forKey: .profileId)
    // Missing in games of app 1.3 and older.
    isComputer = try container.decodeIfPresent(Bool.self, forKey: .isComputer) ?? false
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(profileId, forKey: .profileId)
    if isComputer {
      try container.encode(isComputer, forKey: .isComputer)
    }
  }
}

public struct RoundEntry: Hashable, Codable, Sendable {
  public var bet: Int?
  public var got: Int?

  public init(bet: Int? = nil, got: Int? = nil) {
    self.bet = bet
    self.got = got
  }

  public func pointsDelta() throws -> Int {
    guard let bet, let got else {
      throw DomainError.missingInputs
    }
    if bet == got {
      return 20 + 10 * bet
    }
    return -10 * abs(bet - got)
  }
}

/// The trump of a round. Only noted down: no rule and no score depends on it.
public enum Trump: String, Codable, CaseIterable, Sendable {
  case red
  case yellow
  case green
  case blue
  /// A Jester was turned up, or no card was left to turn up.
  case noTrump
}

public struct Round: Hashable, Sendable {
  public var handSize: Int
  public var dealer: UUID
  public var entries: [UUID: RoundEntry]
  public var isFinalized: Bool
  /// True after the cloud-card adjustment was committed for this round (only one cloud card per round).
  public var cloudCardResolved: Bool
  /// True when the Bomb was played: declared while the round is open (`GameCommand.setBombPlayed`, host only) and/or
  /// set when the round was finalized with `.gotSumEqualsHandSizeMinusOne`.
  /// Rounds stored before this flag existed decode as `false`; use `inferredBombPlayed` to read it.
  public var bombPlayed: Bool
  /// `nil`: nobody noted it down.
  public var trump: Trump?

  public init(
    handSize: Int,
    dealer: UUID,
    entries: [UUID: RoundEntry],
    isFinalized: Bool = false,
    cloudCardResolved: Bool = false,
    bombPlayed: Bool = false,
    trump: Trump? = nil
  ) {
    self.handSize = handSize
    self.dealer = dealer
    self.entries = entries
    self.isFinalized = isFinalized
    self.cloudCardResolved = cloudCardResolved
    self.bombPlayed = bombPlayed
    self.trump = trump
  }
}

extension Round: Codable {
  private enum CodingKeys: String, CodingKey {
    case handSize
    case dealer
    case entries
    case isFinalized
    case cloudCardResolved
    case bombPlayed
    case trump
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    handSize = try container.decode(Int.self, forKey: .handSize)
    dealer = try container.decode(UUID.self, forKey: .dealer)
    entries = try container.decode([UUID: RoundEntry].self, forKey: .entries)
    isFinalized = try container.decode(Bool.self, forKey: .isFinalized)
    cloudCardResolved = try container.decodeIfPresent(Bool.self, forKey: .cloudCardResolved) ?? false
    bombPlayed = try container.decodeIfPresent(Bool.self, forKey: .bombPlayed) ?? false
    trump = try container.decodeIfPresent(String.self, forKey: .trump).flatMap(Trump.init(rawValue:))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(handSize, forKey: .handSize)
    try container.encode(dealer, forKey: .dealer)
    try container.encode(entries, forKey: .entries)
    try container.encode(isFinalized, forKey: .isFinalized)
    try container.encode(cloudCardResolved, forKey: .cloudCardResolved)
    try container.encode(bombPlayed, forKey: .bombPlayed)
    try container.encodeIfPresent(trump, forKey: .trump)
  }
}

extension Round {
  public var areAllBetsPlaced: Bool {
    entries.values.allSatisfy { $0.bet != nil }
  }

  public var areAllTricksEntered: Bool {
    entries.values.allSatisfy { $0.got != nil }
  }

  /// Whether the Bomb was played in this round: the stored `bombPlayed` flag, or—for finalized rounds saved before
  /// that flag existed—inferred from the won tricks (sum == `handSize - 1`, which finalize only accepts with the Bomb).
  public var inferredBombPlayed: Bool {
    if bombPlayed { return true }
    guard isFinalized, entries.values.allSatisfy({ $0.got != nil }) else { return false }
    let gotSum = entries.values.reduce(0) { $0 + ($1.got ?? 0) }
    return gotSum == handSize - 1
  }

  public func validateConstraints(
    players: [Player],
    gameConstraints: [Constraint.GameConstraint],
    roundConstraints: [Constraint.RoundConstraint]
  ) throws {
    if handSize <= 0 {
      throw DomainError.invalidHandSize(handSize)
    }

    let playerIds = Set(players.map(\.id))
    guard playerIds.contains(dealer) else {
      throw DomainError.unknownPlayerId(dealer)
    }
    guard Set(entries.keys) == playerIds else {
      throw DomainError.entriesDoNotMatchPlayers
    }

    for (pid, entry) in entries {
      if let bet = entry.bet, !(0...handSize).contains(bet) {
        throw DomainError.invalidBet(playerId: pid, bet: bet, handSize: handSize)
      }
      if let got = entry.got, !(0...handSize).contains(got) {
        throw DomainError.invalidGot(playerId: pid, got: got, handSize: handSize)
      }
    }

    for constraint in gameConstraints {
      let wrapped: Constraint = .game(constraint)
      if !wrapped.isSatisfied(round: self, players: players) {
        throw DomainError.constraintNotSatisfied(wrapped)
      }
    }
    for constraint in roundConstraints {
      let wrapped: Constraint = .round(constraint)
      if !wrapped.isSatisfied(round: self, players: players) {
        throw DomainError.constraintNotSatisfied(wrapped)
      }
    }
  }

  public func pointsDeltas() throws -> [UUID: Int] {
    var deltas: [UUID: Int] = [:]
    deltas.reserveCapacity(entries.count)
    for (pid, entry) in entries {
      deltas[pid] = try entry.pointsDelta()
    }
    return deltas
  }
}

