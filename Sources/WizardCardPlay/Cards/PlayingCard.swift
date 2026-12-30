import WizardDomain

/// One card of the deck. Every card exists once, so the value itself identifies it.
public enum PlayingCard: Hashable, Sendable {
  /// 1…13
  case number(Suit, Int)
  /// The four Wizards are equal; the suit only picks the artwork. Same for the Jesters.
  case wizard(Suit)
  case jester(Suit)
  case special(SpecialCard)

  public static let numbers = 1...13

  public var number: (suit: Suit, value: Int)? {
    if case .number(let suit, let value) = self { return (suit, value) }
    return nil
  }

  /// Wizards, Jesters and special cards may always be played. Only number cards have to follow suit.
  public var mayAlwaysBePlayed: Bool { number == nil }

  /// Turned up for trump, this card lets a player pick the trump suit.
  public var letsPlayerChooseTrump: Bool {
    switch self {
    case .number, .jester:
      return false
    case .wizard:
      return true
    case .special(let card):
      switch card {
      case .dragon, .werewolf, .juggler, .cloud, .shapeshifter, .vampire:
        return true
      case .fairy, .bomb, .witch:
        return false
      }
    }
  }
}

/// Stored and sent as a short code ("r7", "Wb", "Jy", "dragon").
extension PlayingCard: Codable {
  public var code: String {
    switch self {
    case .number(let suit, let value):
      return "\(suit.letter)\(value)"
    case .wizard(let suit):
      return "W\(suit.letter)"
    case .jester(let suit):
      return "J\(suit.letter)"
    case .special(let card):
      return card.rawValue
    }
  }

  public init?(code: String) {
    if let special = SpecialCard(rawValue: code) {
      self = .special(special)
      return
    }
    guard let first = code.first else { return nil }
    let rest = String(code.dropFirst())
    switch first {
    case "W":
      guard let suit = Suit(letter: rest) else { return nil }
      self = .wizard(suit)
    case "J":
      guard let suit = Suit(letter: rest) else { return nil }
      self = .jester(suit)
    default:
      guard let suit = Suit(letter: String(first)), let value = Int(rest), Self.numbers.contains(value) else {
        return nil
      }
      self = .number(suit, value)
    }
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let code = try container.decode(String.self)
    guard let card = PlayingCard(code: code) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown card \(code)")
    }
    self = card
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(code)
  }
}

extension Suit {
  fileprivate var letter: String { String(rawValue.prefix(1)) }

  fileprivate init?(letter: String) {
    guard let suit = Suit.allCases.first(where: { $0.letter == letter }) else { return nil }
    self = suit
  }
}
