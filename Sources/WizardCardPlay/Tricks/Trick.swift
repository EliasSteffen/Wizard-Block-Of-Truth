import Foundation
import WizardDomain

/// One card from everyone, in the order they were played.
public struct Trick: Hashable, Codable, Sendable {
  /// What everyone after the first player has to follow.
  public enum LeadSuit: Hashable, Sendable {
    /// Nobody has played a card with a suit yet, only cards that count like a Jester.
    case open
    /// A Wizard (or Dragon) came first: no suit for the whole trick.
    case none
    case suit(Suit)
  }

  public let leader: UUID
  public internal(set) var plays: [PlayedCard]

  init(leader: UUID, plays: [PlayedCard] = []) {
    self.leader = leader
    self.plays = plays
  }

  public var leadSuit: LeadSuit {
    for play in plays {
      switch play.role {
      case .suited(let suit, _):
        return .suit(suit)
      case .wizard, .dragon:
        return .none
      case .jester, .fairy, .bomb, .witch, nil:
        continue
      }
    }
    return .open
  }

  public var isBombed: Bool {
    plays.contains { $0.role == .bomb }
  }

  /// The trick as it was after its first `count` cards, to show it one card at a time.
  public func prefix(_ count: Int) -> Trick {
    Trick(leader: leader, plays: Array(plays.prefix(count)))
  }

  mutating func declareLastPlay(_ declaration: Declaration) {
    guard let last = plays.indices.last else { return }
    plays[last].declaration = declaration
  }

  func contains(effect: SpecialCard) -> Bool {
    plays.contains { $0.effect == effect }
  }

  /// Who has the best card, ignoring a Bomb (then this player only leads the next trick). `nil` for an empty trick.
  public func strongestSeat(trump: Suit?) -> UUID? {
    let candidates = plays.filter { $0.role != .bomb }

    func first(_ role: CardRole) -> UUID? {
      candidates.first { $0.role == role }?.seat
    }

    if let dragon = first(.dragon) {
      return first(.fairy) ?? dragon
    }
    if let wizard = first(.wizard) {
      return wizard
    }
    if let trump, let seat = highest(of: trump, in: candidates) {
      return seat
    }
    if case .suit(let lead) = leadSuit, let seat = highest(of: lead, in: candidates) {
      return seat
    }
    // Only cards without a suit are left. From high to low: Jester, Fairy, Witch.
    return first(.jester) ?? first(.fairy) ?? first(.witch) ?? plays.first?.seat
  }

  private func highest(of suit: Suit, in candidates: [PlayedCard]) -> UUID? {
    var best: (seat: UUID, strength: Int)?
    for play in candidates {
      guard case .suited(suit, let strength)? = play.role, strength > best?.strength ?? 0 else { continue }
      best = (play.seat, strength)
    }
    return best?.seat
  }

  /// The cards of `hand` that may be played next.
  public func playableCards(from hand: [PlayingCard]) -> [PlayingCard] {
    guard case .suit(let lead) = leadSuit, hand.contains(where: { $0.number?.suit == lead }) else { return hand }
    return hand.filter { $0.mayAlwaysBePlayed || $0.number?.suit == lead }
  }
}

/// A trick everyone has played to.
public struct CompletedTrick: Hashable, Codable, Sendable {
  /// What the Witch did after the trick.
  public struct Exchange: Hashable, Codable, Sendable {
    public let seat: UUID
    public let gave: PlayingCard
    public let took: PlayingCard
  }

  /// What the Cloud did after the trick. The bets are `nil` for whoever may not know them.
  public struct BetChange: Hashable, Codable, Sendable {
    public let seat: UUID
    public internal(set) var old: Int?
    public internal(set) var new: Int?
  }

  public let trick: Trick
  /// `nil` when a Bomb was in the trick.
  public let winner: UUID?
  /// The winner, or with a Bomb whoever would have won.
  public let nextLeader: UUID
  public internal(set) var exchange: Exchange?
  public internal(set) var betChange: BetChange?

  init(trick: Trick, trump: Suit?) {
    let strongest = trick.strongestSeat(trump: trump) ?? trick.leader
    self.trick = trick
    self.winner = trick.isBombed ? nil : strongest
    self.nextLeader = strongest
  }
}
