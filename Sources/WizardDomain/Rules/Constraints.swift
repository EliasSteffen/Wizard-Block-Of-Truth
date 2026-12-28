import Foundation

public enum Constraint: Codable, Sendable, Hashable {
  case game(GameConstraint)
  case round(RoundConstraint)

  public enum GameConstraint: String, Codable, Sendable, Hashable, CaseIterable {
    /// All `bet` values must NOT equal `handSize`.
    case betSumNotEqualHandSize

    /// "Canadian rule": a dealer who leads the game alone may not make the bets add up to `handSize`, except with a
    /// bet of zero. Whether the dealer leads is decided by `Game.gameConstraints(forRoundAt:)`; the constraint itself
    /// only looks at the round.
    case leadingDealerMayNotEvenBets
  }

  public enum RoundConstraint: String, Codable, Sendable, Hashable, CaseIterable {
    /// All `got` values must equal `handSize`.
    case gotSumEqualsHandSize

    /// All `got` values must equal `handSize - 1`. Because the "Bomb" card was played and therefore the whole trick amount is reduced by one.
    case gotSumEqualsHandSizeMinusOne
  }
}

extension Constraint {
  public var title: String {
    switch self {
    case .game(let gameConstraint):
      return gameConstraint.title
    case .round(let roundConstraint):
      return roundConstraint.title
    }
  }

  public var showOnFailure: String {
    switch self {
    case .game(let gameConstraint):
      return gameConstraint.showOnFailure
    case .round(let roundConstraint):
      return roundConstraint.showOnFailure
    }
  }

  public func isSatisfied(round: Round, players: [Player]) -> Bool {
    switch self {
    case .game(let gameConstraint):
      return gameConstraint.isSatisfied(round: round, players: players)
    case .round(let roundConstraint):
      return roundConstraint.isSatisfied(round: round, players: players)
    }
  }
}

extension Constraint.GameConstraint {
  public var titleKey: String {
    switch self {
    case .betSumNotEqualHandSize:
      return "Domain.Constraint.Game.BetSumNotEqualHandSize.Title"
    case .leadingDealerMayNotEvenBets:
      return "Domain.Constraint.Game.LeadingDealerMayNotEvenBets.Title"
    }
  }

  public var showOnFailureKey: String {
    switch self {
    case .betSumNotEqualHandSize:
      return "Domain.Constraint.Game.BetSumNotEqualHandSize.Failure"
    case .leadingDealerMayNotEvenBets:
      return "Domain.Constraint.Game.LeadingDealerMayNotEvenBets.Failure"
    }
  }

  public var title: String {
    switch self {
    case .betSumNotEqualHandSize:
      return String(localized: "Domain.Constraint.Game.BetSumNotEqualHandSize.Title", defaultValue: "Sum of all Bets is not allowed to be equal to the hand size")
    case .leadingDealerMayNotEvenBets:
      return String(localized: "Domain.Constraint.Game.LeadingDealerMayNotEvenBets.Title", defaultValue: "A dealer who leads alone may not make the bets come out even")
    }
  }

  public var showOnFailure: String {
    switch self {
    case .betSumNotEqualHandSize:
      return String(localized: "Domain.Constraint.Game.BetSumNotEqualHandSize.Failure", defaultValue: "Bets cannot add up to the hand size.")
    case .leadingDealerMayNotEvenBets:
      return String(localized: "Domain.Constraint.Game.LeadingDealerMayNotEvenBets.Failure", defaultValue: "The dealer leads alone and may not make the bets add up to the hand size.")
    }
  }

  public func isSatisfied(round: Round, players: [Player]) -> Bool {
    switch self {
    case .betSumNotEqualHandSize:
      // Initial bids must not sum to hand size; after cloud-card adjustment the sum may equal hand size.
      if round.cloudCardResolved { return true }
      guard round.entries.values.allSatisfy({ $0.bet != nil }) else { return true }
      let betSum = round.entries.values.reduce(0) { $0 + ($1.bet ?? 0) }
      return betSum != round.handSize

    case .leadingDealerMayNotEvenBets:
      if round.cloudCardResolved { return true }
      guard round.entries.values.allSatisfy({ $0.bet != nil }) else { return true }
      if round.entries[round.dealer]?.bet == 0 { return true }
      let betSum = round.entries.values.reduce(0) { $0 + ($1.bet ?? 0) }
      return betSum != round.handSize
    }
  }
}

extension Constraint.RoundConstraint {
  public var titleKey: String {
    switch self {
    case .gotSumEqualsHandSize:
      return "Domain.Constraint.Round.GotSumEqualsHandSize.Title"
    case .gotSumEqualsHandSizeMinusOne:
      return "Domain.Constraint.Round.GotSumEqualsHandSizeMinusOne.Title"
    }
  }

  public var showOnFailureKey: String {
    switch self {
    case .gotSumEqualsHandSize:
      return "Domain.Constraint.Round.GotSumEqualsHandSize.Failure"
    case .gotSumEqualsHandSizeMinusOne:
      return "Domain.Constraint.Round.GotSumEqualsHandSizeMinusOne.Failure"
    }
  }

  public var title: String {
    switch self {
    case .gotSumEqualsHandSize:
      return String(localized: "Domain.Constraint.Round.GotSumEqualsHandSize.Title", defaultValue: "Sum of all Won tricks must be equal to the Hand Size")
    case .gotSumEqualsHandSizeMinusOne:
      return String(localized: "Domain.Constraint.Round.GotSumEqualsHandSizeMinusOne.Title", defaultValue: "\(Cards.Bomb.name) was played")
    }
  }

  public var showOnFailure: String {
    switch self {
    case .gotSumEqualsHandSize:
      return String(localized: "Domain.Constraint.Round.GotSumEqualsHandSize.Failure", defaultValue: "Won tricks must add up to the hand size.")
    case .gotSumEqualsHandSizeMinusOne:
      return String(localized: "Domain.Constraint.Round.GotSumEqualsHandSizeMinusOne.Failure", defaultValue: "With \(Cards.Bomb.name), won tricks must add up to hand size - 1.")
    }
  }

  public func isSatisfied(round: Round, players: [Player]) -> Bool {
    switch self {
    case .gotSumEqualsHandSize:
      guard round.entries.values.allSatisfy({ $0.got != nil }) else { return true }
      let gotSum = round.entries.values.reduce(0) { $0 + ($1.got ?? 0) }
      return gotSum == round.handSize

    case .gotSumEqualsHandSizeMinusOne:
      guard round.entries.values.allSatisfy({ $0.got != nil }) else { return true }
      let gotSum = round.entries.values.reduce(0) { $0 + ($1.got ?? 0) }
      return gotSum == round.handSize - 1
    }
  }
}

