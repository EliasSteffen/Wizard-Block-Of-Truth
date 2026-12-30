import Foundation
import WizardDomain

/// What a player says while playing a card that can be several things.
public enum Declaration: Hashable, Codable, Sendable {
  /// Juggler and Cloud take a suit.
  case suit(Suit)
  /// The Shapeshifter is one or the other.
  case wizard
  case jester
}

/// What a card counts as within its trick.
enum CardRole: Hashable {
  /// `strength` counts in quarters, because the Juggler is a 7½ and the Cloud a 9¾.
  case suited(Suit, strength: Int)
  case wizard
  case jester
  case dragon
  case fairy
  case bomb
  case witch
}

/// A card on the table.
public struct PlayedCard: Hashable, Codable, Sendable {
  public let seat: UUID
  public let card: PlayingCard
  /// The turned-up card a Vampire copies.
  public internal(set) var copy: PlayingCard?
  public internal(set) var declaration: Declaration?

  init(seat: UUID, card: PlayingCard, copy: PlayingCard? = nil, declaration: Declaration? = nil) {
    self.seat = seat
    self.card = card
    self.copy = copy
    self.declaration = declaration
  }

  /// The card whose effects apply: a Vampire is what it copies.
  public var effectiveCard: PlayingCard { copy ?? card }

  /// Special effect of this card, also when a Vampire copies it.
  public var effect: SpecialCard? {
    if case .special(let card) = effectiveCard { return card }
    return nil
  }

  /// What the player has to choose from; empty when the card speaks for itself.
  public var possibleDeclarations: [Declaration] {
    switch effect {
    case .shapeshifter:
      return [.wizard, .jester]
    case .juggler, .cloud:
      return Suit.allCases.map { .suit($0) }
    default:
      return []
    }
  }

  var needsDeclaration: Bool { declaration == nil && !possibleDeclarations.isEmpty }

  /// `nil` while the declaration is missing.
  var role: CardRole? {
    switch effectiveCard {
    case .number(let suit, let value):
      return .suited(suit, strength: value * 4)
    case .wizard:
      return .wizard
    case .jester:
      return .jester
    case .special(let special):
      switch special {
      case .dragon:
        return .dragon
      case .fairy:
        return .fairy
      case .bomb:
        return .bomb
      case .witch:
        return .witch
      case .juggler:
        return suited(strength: 30)
      case .cloud:
        return suited(strength: 39)
      case .shapeshifter:
        return declaration.map { $0 == .wizard ? .wizard : .jester }
      case .werewolf, .vampire:
        // Never on the table as itself: the Werewolf is swapped before the bets, the Vampire is its copy.
        return .jester
      }
    }
  }

  private func suited(strength: Int) -> CardRole? {
    guard case .suit(let suit)? = declaration else { return nil }
    return .suited(suit, strength: strength)
  }
}
