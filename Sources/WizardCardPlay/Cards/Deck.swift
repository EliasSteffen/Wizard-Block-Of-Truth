import WizardDomain

public enum Deck {
  /// 60 cards plus the special cards of the game.
  public static func cards(with specialCards: Set<SpecialCard>) -> [PlayingCard] {
    var cards: [PlayingCard] = []
    for suit in Suit.allCases {
      cards.append(contentsOf: PlayingCard.numbers.map { .number(suit, $0) })
      cards.append(.wizard(suit))
      cards.append(.jester(suit))
    }
    cards.append(contentsOf: specialCards.sortedForDisplay.map { .special($0) })
    return cards
  }
}

/// Puts a deck in order before it is dealt, first card on top. The only source of chance in the engine.
public protocol DeckShuffling: Sendable {
  func shuffled(_ deck: [PlayingCard]) -> [PlayingCard]
}

public struct SystemShuffler: DeckShuffling {
  public init() {}

  public func shuffled(_ deck: [PlayingCard]) -> [PlayingCard] {
    deck.shuffled()
  }
}
