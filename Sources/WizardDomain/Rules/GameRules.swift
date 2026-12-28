import Foundation

/// How bets are made known at the table.
public enum BiddingStyle: String, Codable, Sendable, Hashable, CaseIterable {
  /// In turn, out loud, starting left of the dealer.
  case open
  /// "Verdeckter Tipp": everyone writes the bet down, all are revealed together before the first trick.
  case hidden
  /// "Geheime Vorhersage": the bets stay secret until the round is played.
  case secret
}

/// Which bet totals are allowed. A readable view of the bet-sum constraints in `GameRules.gameConstraints`.
public enum BetSumRule: String, Codable, Sendable, Hashable, CaseIterable {
  /// The bets may add up to anything.
  case any
  /// "Plus/Minus One": the bets may never add up to the number of tricks.
  case neverEven
  /// "Canadian rule": only a dealer who leads alone may not make the bets come out even; a bet of zero is always fine.
  case leadingDealer

  public var gameConstraints: [Constraint.GameConstraint] {
    switch self {
    case .any:
      return []
    case .neverEven:
      return [.betSumNotEqualHandSize]
    case .leadingDealer:
      return [.leadingDealerMayNotEvenBets]
    }
  }
}

/// Everything that can be chosen about how a game is played. Fixed once the first round is finalized
/// (`Game.setRules(_:)`), the length already once the game has started.
public struct GameRules: Hashable, Sendable {
  public var gameConstraints: [Constraint.GameConstraint]
  /// "First round may come out even": waives the bet-sum rule in round 1 (`Game.gameConstraints(forRoundAt:)`).
  public var firstRoundBetSumMayEqualHandSize: Bool
  public var bidding: BiddingStyle
  public var length: GameLength
  public var specialCards: Set<SpecialCard>
  /// "Foresight" / "Hellsehen": in a round with one card everyone holds it to their forehead and sees all but their own.
  public var foresight: Bool

  public init(
    gameConstraints: [Constraint.GameConstraint] = [],
    firstRoundBetSumMayEqualHandSize: Bool = false,
    bidding: BiddingStyle = .open,
    length: GameLength = .classic,
    specialCards: Set<SpecialCard> = [],
    foresight: Bool = false
  ) {
    self.gameConstraints = gameConstraints
    self.firstRoundBetSumMayEqualHandSize = firstRoundBetSumMayEqualHandSize
    self.bidding = bidding
    self.length = length
    self.specialCards = specialCards
    self.foresight = foresight
  }

  /// The bet-sum rule behind `gameConstraints`.
  public var betSumRule: BetSumRule {
    get {
      if gameConstraints.contains(.betSumNotEqualHandSize) { return .neverEven }
      if gameConstraints.contains(.leadingDealerMayNotEvenBets) { return .leadingDealer }
      return .any
    }
    set {
      gameConstraints.removeAll { $0 == .betSumNotEqualHandSize || $0 == .leadingDealerMayNotEvenBets }
      gameConstraints.append(contentsOf: newValue.gameConstraints)
    }
  }

  /// Bets written down in secret cannot follow a bet-sum rule: nobody knows the total while betting.
  public var betSumRuleApplies: Bool {
    bidding == .open && betSumRule != .any
  }
}

extension GameRules: Codable {
  private enum CodingKeys: String, CodingKey {
    case gameConstraints
    case firstRoundBetSumMayEqualHandSize
    case bidding
    case length
    case specialCards
    case foresight
  }

  /// Missing fields decode to their defaults, so rules stored by an older version stay readable.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      gameConstraints: try container.decodeIfPresent([Constraint.GameConstraint].self, forKey: .gameConstraints) ?? [],
      firstRoundBetSumMayEqualHandSize:
        try container.decodeIfPresent(Bool.self, forKey: .firstRoundBetSumMayEqualHandSize) ?? false,
      bidding: try container.decodeIfPresent(BiddingStyle.self, forKey: .bidding) ?? .open,
      length: try container.decodeIfPresent(GameLength.self, forKey: .length) ?? .classic,
      specialCards: Set(try container.decodeIfPresent([SpecialCard].self, forKey: .specialCards) ?? []),
      foresight: try container.decodeIfPresent(Bool.self, forKey: .foresight) ?? false
    )
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(gameConstraints, forKey: .gameConstraints)
    try container.encode(firstRoundBetSumMayEqualHandSize, forKey: .firstRoundBetSumMayEqualHandSize)
    try container.encode(bidding, forKey: .bidding)
    try container.encode(length, forKey: .length)
    try container.encode(specialCards.sortedForDisplay, forKey: .specialCards)
    try container.encode(foresight, forKey: .foresight)
  }
}

/// Ready-made rule sets for a new game. Any change to single rules makes it `nil` ("custom").
public enum GameRulesPreset: String, Codable, Sendable, Hashable, CaseIterable {
  /// The rules printed in the box: all rounds, any bet total, no special cards.
  case classic
  /// Amigo tournament rules: ten rounds, Plus/Minus One except in a round with a single card.
  case tournament
  /// Anniversary edition: all rounds with the nine special cards, Plus/Minus One.
  case anniversary
  /// Wizard Maximus: five rounds with the whole deck.
  case maximus

  public var rules: GameRules {
    switch self {
    case .classic:
      return GameRules()
    case .tournament:
      return GameRules(
        gameConstraints: [.betSumNotEqualHandSize],
        firstRoundBetSumMayEqualHandSize: true,
        length: .tournament
      )
    case .anniversary:
      return GameRules(gameConstraints: [.betSumNotEqualHandSize], specialCards: SpecialCard.edition30)
    case .maximus:
      return GameRules(length: .maximus)
    }
  }

  /// The preset with exactly these rules, if any.
  public init?(matching rules: GameRules) {
    guard let preset = Self.allCases.first(where: { $0.rules == rules }) else { return nil }
    self = preset
  }
}
