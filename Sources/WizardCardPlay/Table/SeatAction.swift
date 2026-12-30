import WizardDomain

/// Everything a player can do at the table. What is possible right now is in `SeatOptions`.
public enum SeatAction: Hashable, Codable, Sendable {
  /// The dealer shuffles and deals the next round.
  case deal
  case chooseTrump(Trump)
  case bet(Int)
  case play(PlayingCard)
  /// Says what the card just played is (Shapeshifter, Juggler, Cloud).
  case declare(Declaration)
  /// Cloud: the winner's new bet.
  case changeBet(Int)
  /// Juggler: a card for the next player.
  case pass(PlayingCard)
  /// Witch: a hand card for a card of the trick.
  case exchange(give: PlayingCard, take: PlayingCard)
}

/// What a player may do right now. The only place that decides it: the table checks actions against it, the screens
/// enable controls from it and the computer player picks from it.
public enum SeatOptions: Hashable, Codable, Sendable {
  case nothing
  case deal
  case chooseTrump([Trump])
  case bet([Int])
  case play([PlayingCard])
  case declare([Declaration])
  case changeBet([Int])
  case pass([PlayingCard])
  case exchange(give: [PlayingCard], take: [PlayingCard])

  public func allows(_ action: SeatAction) -> Bool {
    switch (self, action) {
    case (.deal, .deal):
      return true
    case (.chooseTrump(let trumps), .chooseTrump(let trump)):
      return trumps.contains(trump)
    case (.bet(let bets), .bet(let bet)):
      return bets.contains(bet)
    case (.play(let cards), .play(let card)):
      return cards.contains(card)
    case (.declare(let declarations), .declare(let declaration)):
      return declarations.contains(declaration)
    case (.changeBet(let bets), .changeBet(let bet)):
      return bets.contains(bet)
    case (.pass(let cards), .pass(let card)):
      return cards.contains(card)
    case (.exchange(let gives, let takes), .exchange(let give, let take)):
      return gives.contains(give) && takes.contains(take)
    default:
      return false
    }
  }
}

/// Why the table refused an action.
public enum CardPlayError: Error, Hashable, Sendable {
  case unknownSeat
  case notYourTurn
  case cardNotInHand
  case mustFollowSuit
  /// The right kind of action with a value that is not possible, e.g. a bet the rules forbid.
  case notAllowed
  /// Meant for a trick that is over.
  case outdated
}
