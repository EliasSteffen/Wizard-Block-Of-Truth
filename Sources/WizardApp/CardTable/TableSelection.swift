import WizardCardPlay

/// What the player has picked on the screen but not sent yet.
struct TableSelection: Equatable {
  var handCard: PlayingCard?
  /// Witch: the card of the trick to take.
  var trickCard: PlayingCard?

  /// The move the picks add up to; `nil` while something is missing or not possible.
  func action(for options: SeatOptions) -> SeatAction? {
    let action: SeatAction? = switch options {
    case .play:
      handCard.map(SeatAction.play)
    case .pass:
      handCard.map(SeatAction.pass)
    case .exchange:
      if let handCard, let trickCard { .exchange(give: handCard, take: trickCard) } else { nil }
    case .nothing, .deal, .chooseTrump, .bet, .declare, .changeBet:
      nil
    }
    return action.flatMap { options.allows($0) ? $0 : nil }
  }

  /// What is left when the table moves on: a card picked while waiting stays picked if it may be played then.
  func carried(to view: SeatView) -> TableSelection {
    let cards = view.options.handCards ?? view.hand
    return TableSelection(handCard: handCard.flatMap { cards.contains($0) ? $0 : nil })
  }
}

extension SeatOptions {
  /// Cards of the own hand to pick from; `nil` when no hand card is asked for.
  var handCards: [PlayingCard]? {
    switch self {
    case .play(let cards), .pass(let cards), .exchange(let cards, _):
      return cards
    case .nothing, .deal, .chooseTrump, .bet, .declare, .changeBet:
      return nil
    }
  }

  /// `nil` when no bet is asked for.
  var bets: [Int]? {
    if case .bet(let bets) = self { return bets }
    return nil
  }

  /// Cards of the trick to pick from.
  var trickCards: [PlayingCard] {
    if case .exchange(_, let cards) = self { return cards }
    return []
  }
}
