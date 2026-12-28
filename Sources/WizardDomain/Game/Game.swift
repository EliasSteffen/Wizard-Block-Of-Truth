import Foundation

public struct Game: Hashable, Codable, Sendable {
  public var id: UUID
  public var name: String
  public var mode: GameMode
  public var players: [Player] // order matters (dealer rotation)
  public var rounds: [Round]
  public var currentRoundIndex: Int
  /// How this game is played. Change it with `setRules(_:)`.
  public private(set) var rules: GameRules

  private enum CodingKeys: String, CodingKey {
    case id
    case name
    case mode
    case playWithSpecialCards
    case players
    case rounds
    case currentRoundIndex
    case gameConstraints
    case firstRoundBetSumMayEqualHandSize
    case bidding
    case length
    case specialCards
    case foresight

    // Legacy key (pre split into game/round constraints).
    case additionalConstraints
  }

  /// Convenience for the classic rules: `playWithSpecialCards` means the seven cards of the 25-year edition.
  public init(
    id: UUID,
    name: String,
    mode: GameMode,
    playWithSpecialCards: Bool = true,
    players: [Player],
    rounds: [Round] = [],
    currentRoundIndex: Int? = nil,
    gameConstraints: [Constraint.GameConstraint] = [.betSumNotEqualHandSize],
    firstRoundBetSumMayEqualHandSize: Bool = false
  ) throws {
    try self.init(
      id: id,
      name: name,
      mode: mode,
      players: players,
      rounds: rounds,
      currentRoundIndex: currentRoundIndex,
      rules: GameRules(
        gameConstraints: gameConstraints,
        firstRoundBetSumMayEqualHandSize: firstRoundBetSumMayEqualHandSize,
        specialCards: playWithSpecialCards ? SpecialCard.edition25 : []
      )
    )
  }

  public init(
    id: UUID,
    name: String,
    mode: GameMode,
    players: [Player],
    rounds: [Round] = [],
    currentRoundIndex: Int? = nil,
    rules: GameRules
  ) throws {
    guard (2...6).contains(players.count) else {
      throw DomainError.invalidPlayerCount(players.count)
    }
    guard Set(players.map(\.id)).count == players.count else {
      throw DomainError.duplicatePlayerIds
    }
    self.id = id
    self.name = name
    self.mode = mode
    self.players = players
    self.rounds = rounds
    self.currentRoundIndex = currentRoundIndex ?? max(0, rounds.count - 1)
    self.rules = rules

    if rounds.isEmpty {
      // Require caller to create first round via command so rules are consistent.
      self.currentRoundIndex = 0
    } else if !(0..<rounds.count).contains(self.currentRoundIndex) {
      throw DomainError.invalidCurrentRoundIndex(self.currentRoundIndex)
    }
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let id = try container.decode(UUID.self, forKey: .id)
    let name = try container.decode(String.self, forKey: .name)
    let mode = try container.decode(GameMode.self, forKey: .mode)
    let playWithSpecialCards = try container.decodeIfPresent(Bool.self, forKey: .playWithSpecialCards) ?? true
    let players = try container.decode([Player].self, forKey: .players)
    let rounds = try container.decode([Round].self, forKey: .rounds)
    let currentRoundIndex = try container.decode(Int.self, forKey: .currentRoundIndex)

    let decodedGameConstraints: [Constraint.GameConstraint]
    if let gc = try container.decodeIfPresent([Constraint.GameConstraint].self, forKey: .gameConstraints) {
      decodedGameConstraints = gc
    } else if let legacy = try container.decodeIfPresent([String].self, forKey: .additionalConstraints) {
      decodedGameConstraints = legacy.compactMap { raw in
        Constraint.GameConstraint(rawValue: raw)
      }
    } else {
      decodedGameConstraints = []
    }
    let firstRoundBetSumMayEqualHandSize =
      try container.decodeIfPresent(Bool.self, forKey: .firstRoundBetSumMayEqualHandSize) ?? false
    // Games saved before single cards could be picked only know "with special cards" (25-year edition).
    let specialCards = try container.decodeIfPresent([SpecialCard].self, forKey: .specialCards).map { Set($0) }
      ?? (playWithSpecialCards ? SpecialCard.edition25 : [])

    try self.init(
      id: id,
      name: name,
      mode: mode,
      players: players,
      rounds: rounds,
      currentRoundIndex: currentRoundIndex,
      rules: GameRules(
        gameConstraints: decodedGameConstraints,
        firstRoundBetSumMayEqualHandSize: firstRoundBetSumMayEqualHandSize,
        bidding: try container.decodeIfPresent(BiddingStyle.self, forKey: .bidding) ?? .open,
        length: try container.decodeIfPresent(GameLength.self, forKey: .length) ?? .classic,
        specialCards: specialCards,
        foresight: try container.decodeIfPresent(Bool.self, forKey: .foresight) ?? false
      )
    )
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(name, forKey: .name)
    try container.encode(mode, forKey: .mode)
    try container.encode(playWithSpecialCards, forKey: .playWithSpecialCards)
    try container.encode(players, forKey: .players)
    try container.encode(rounds, forKey: .rounds)
    try container.encode(currentRoundIndex, forKey: .currentRoundIndex)
    try container.encode(gameConstraints, forKey: .gameConstraints)
    try container.encode(firstRoundBetSumMayEqualHandSize, forKey: .firstRoundBetSumMayEqualHandSize)
    try container.encode(rules.bidding, forKey: .bidding)
    try container.encode(rules.length, forKey: .length)
    try container.encode(rules.specialCards.sortedForDisplay, forKey: .specialCards)
    try container.encode(rules.foresight, forKey: .foresight)

    // Encode legacy key too, so older stored snapshots stay readable by older builds.
    var legacy: [String] = [Constraint.RoundConstraint.gotSumEqualsHandSize.rawValue]
    legacy.append(contentsOf: gameConstraints.map(\.rawValue))
    try container.encode(legacy, forKey: .additionalConstraints)
  }

  public var maxHandSizeClassic: Int {
    Rules.maxHandSize(deckSize: 60, playerCount: players.count)
  }

  /// Hand size of every planned round, in order.
  public var plannedHandSizes: [Int] {
    rules.length.handSizes(playerCount: players.count)
  }

  public var totalRoundsPlanned: Int {
    plannedHandSizes.count
  }

  /// Every planned round is finalized.
  public var isFinished: Bool {
    guard let lastRound = rounds.last, lastRound.isFinalized else { return false }
    return rounds.count >= totalRoundsPlanned
  }

  /// The round at `index` is the last one of the game.
  public func isLastRound(at index: Int) -> Bool {
    index >= totalRoundsPlanned - 1
  }

  /// The anniversary special cards are part of the deck.
  public var playWithSpecialCards: Bool { !rules.specialCards.isEmpty }
  public var specialCards: Set<SpecialCard> { rules.specialCards }
  public var gameConstraints: [Constraint.GameConstraint] { rules.gameConstraints }
  /// House rule "Erste Runde darf aufgehen": in a round with a single card the bets may add up to 1.
  /// Use `gameConstraints(forRoundAt:)` instead of reading this directly.
  public var firstRoundBetSumMayEqualHandSize: Bool { rules.firstRoundBetSumMayEqualHandSize }

  public var hasStarted: Bool { !rounds.isEmpty }

  public var currentRound: Round? {
    guard !rounds.isEmpty else { return nil }
    guard (0..<rounds.count).contains(currentRoundIndex) else { return nil }
    return rounds[currentRoundIndex]
  }

  /// Players in table bidding order for the given round (dealer last).
  public func playersInBettingOrder(for round: Round) -> [Player] {
    Rules.playersInBettingOrder(players: players, dealerId: round.dealer)
  }

  public func totalPoints() throws -> [UUID: Int] {
    var totals: [UUID: Int] = Dictionary(uniqueKeysWithValues: players.map { ($0.id, 0) })
    for round in rounds where round.isFinalized {
      let deltas = try round.pointsDeltas()
      for (pid, delta) in deltas {
        totals[pid, default: 0] += delta
      }
    }
    return totals
  }

  /// Bet and tricks taken (`got`) for the current open round only (nil until entered; cleared after finalize).
  public func scoreboardDisplayValues(for playerId: UUID) -> (bet: Int?, got: Int?) {
    guard let round = currentRound else {
      return (nil, nil)
    }
    let entry = round.entries[playerId]
    return (entry?.bet, entry?.got)
  }

  public mutating func apply(_ command: GameCommand) throws {
    try command.apply(to: &self)
  }

  /// Rules can be changed until the first round is finalized; the length only before the game starts, because it
  /// decides how many cards the first round has.
  public mutating func setRules(_ newRules: GameRules) throws {
    if rounds.contains(where: { $0.isFinalized }) {
      throw DomainError.constraintsLocked
    }
    if hasStarted, newRules.length != rules.length {
      throw DomainError.constraintsLocked
    }
    rules = newRules
  }

  public mutating func setGameConstraints(_ constraints: [Constraint.GameConstraint]) throws {
    var updated = rules
    updated.gameConstraints = constraints
    try setRules(updated)
  }

  public mutating func setFirstRoundBetSumMayEqualHandSize(_ enabled: Bool) throws {
    var updated = rules
    updated.firstRoundBetSumMayEqualHandSize = enabled
    try setRules(updated)
  }

  /// Marks a seat as a known person (player profile) or removes that link. Allowed at any time: it does not change
  /// how the game is played.
  public mutating func linkPlayer(_ playerId: UUID, toProfile profileId: UUID?) {
    guard let index = players.firstIndex(where: { $0.id == playerId }) else { return }
    players[index].profileId = profileId
  }
}

// MARK: - Betting

extension Game {
  /// Game constraints that apply to bidding in the round at `index`. Single source of truth for bet-sum validation:
  /// - nothing applies to bets written down in secret (`BiddingStyle.hidden` / `.secret`): nobody knows the total,
  /// - `firstRoundBetSumMayEqualHandSize` drops `.betSumNotEqualHandSize` in a round with a single card,
  /// - `.leadingDealerMayNotEvenBets` only applies while the round's dealer is alone in the lead.
  public func gameConstraints(forRoundAt index: Int) -> [Constraint.GameConstraint] {
    guard rules.bidding == .open else { return [] }
    return rules.gameConstraints.filter { constraint in
      switch constraint {
      case .betSumNotEqualHandSize:
        return !(rules.firstRoundBetSumMayEqualHandSize && handSize(forRoundAt: index) == 1)
      case .leadingDealerMayNotEvenBets:
        return isDealerLeadingAlone(inRoundAt: index)
      }
    }
  }

  /// Hand size of a round that is dealt or still to come (`nil` past the last round).
  public func handSize(forRoundAt index: Int) -> Int? {
    if rounds.indices.contains(index) { return rounds[index].handSize }
    let planned = plannedHandSizes
    return planned.indices.contains(index) ? planned[index] : nil
  }

  /// The player with strictly the most points before the round at `index`; `nil` with a tie (so always in round 1).
  public func soleLeader(beforeRoundAt index: Int) -> UUID? {
    guard index > 0 else { return nil }
    var totals = Dictionary(players.map { ($0.id, 0) }, uniquingKeysWith: { first, _ in first })
    for round in rounds.prefix(index) where round.isFinalized {
      guard let deltas = try? round.pointsDeltas() else { continue }
      for (playerId, delta) in deltas {
        totals[playerId, default: 0] += delta
      }
    }
    guard let best = totals.values.max() else { return nil }
    let leaders = totals.filter { $0.value == best }
    return leaders.count == 1 ? leaders.first?.key : nil
  }

  private func isDealerLeadingAlone(inRoundAt index: Int) -> Bool {
    guard rounds.indices.contains(index) else { return false }
    return soleLeader(beforeRoundAt: index) == rounds[index].dealer
  }

  /// The one bet `playerId` may not place in the round at `index`, because the bets would come out even. Only known
  /// once every other bet is in; `nil` when any number is fine.
  public func forbiddenBet(for playerId: UUID, inRoundAt index: Int) -> Int? {
    guard rounds.indices.contains(index) else { return nil }
    let round = rounds[index]
    guard !round.isFinalized, !round.cloudCardResolved, round.entries[playerId] != nil else { return nil }
    var othersSum = 0
    for (otherId, entry) in round.entries where otherId != playerId {
      guard let bet = entry.bet else { return nil }
      othersSum += bet
    }
    let evenBet = round.handSize - othersSum
    guard (0...round.handSize).contains(evenBet) else { return nil }
    let isForbidden = gameConstraints(forRoundAt: index).contains { constraint in
      switch constraint {
      case .betSumNotEqualHandSize:
        return true
      case .leadingDealerMayNotEvenBets:
        return playerId == round.dealer && evenBet != 0
      }
    }
    return isForbidden ? evenBet : nil
  }

  /// Whether the bets of the round at `index` may be shown to everyone (see `BiddingStyle`).
  public func areBetsRevealed(inRoundAt index: Int) -> Bool {
    guard rounds.indices.contains(index) else { return true }
    let round = rounds[index]
    if round.isFinalized { return true }
    switch rules.bidding {
    case .open:
      return true
    case .hidden:
      return round.areAllBetsPlaced
    case .secret:
      return round.areAllTricksEntered
    }
  }

  /// "Foresight": in this round everyone sees all cards but their own.
  public func isForesightRound(at index: Int) -> Bool {
    rules.foresight && handSize(forRoundAt: index) == 1
  }
}
