import Foundation
import WizardDomain

/// A decent opponent with a few rules of thumb: bets the tricks its strong cards should win, then tries to win as
/// long as it needs tricks and gets rid of high cards once it has enough. Always decides the same for the same view.
public struct HeuristicAgent: SeatAgent {
  public init() {}

  public func action(for view: SeatView) -> SeatAction? {
    switch view.options {
    case .nothing:
      return nil
    case .deal:
      return .deal
    case .chooseTrump(let trumps):
      return trumps.max { trumpScore($0, in: view) < trumpScore($1, in: view) }.map { .chooseTrump($0) }
    case .bet(let bets):
      let expected = view.hand.isEmpty ? chanceOfHiddenCard(in: view) : expectedTricks(of: view.hand, in: view)
      return closest(to: expected, in: bets).map { .bet($0) }
    case .play(let cards):
      return cardToPlay(from: cards, in: view).map { .play($0) }
    case .declare(let declarations):
      return declaration(from: declarations, in: view).map { .declare($0) }
    case .changeBet(let bets):
      let won = Double(view.seats[view.seat]?.wonTricks ?? 0)
      return closest(to: won + expectedTricks(of: view.hand, in: view), in: bets).map { .changeBet($0) }
    case .pass(let cards):
      return leastUseful(of: cards, in: view).map { .pass($0) }
    case .exchange(let gives, let takes):
      guard let give = leastUseful(of: gives, in: view), let take = mostUseful(of: takes, in: view) else { return nil }
      return .exchange(give: give, take: take)
    }
  }

  // MARK: - Judging cards

  private func needsTricks(_ view: SeatView) -> Bool {
    (view.missingTricks ?? 0) > 0
  }

  /// Roughly how likely `card` wins a trick, 0…1.
  private func strength(of card: PlayingCard, trump: Suit?, playerCount: Int) -> Double {
    switch card {
    case .wizard:
      return 0.95
    case .jester:
      return 0.02
    case .number(let suit, let value):
      let height = Double(value) / Double(PlayingCard.numbers.upperBound)
      if suit == trump { return 0.25 + 0.65 * height }
      return pow(height, 2 + Double(playerCount) / 2) * 0.6
    case .special(let special):
      switch special {
      case .dragon:
        return 0.98
      case .shapeshifter:
        return 0.7
      case .cloud, .vampire:
        return 0.6
      case .juggler:
        return 0.5
      case .fairy, .witch, .bomb, .werewolf:
        return 0.02
      }
    }
  }

  private func strength(of card: PlayingCard, in view: SeatView) -> Double {
    strength(of: card, trump: view.trump?.suit, playerCount: view.game.players.count)
  }

  /// An average hand wins its share of the tricks; a better one more.
  private func expectedTricks(of cards: [PlayingCard], in view: SeatView) -> Double {
    guard !cards.isEmpty else { return 0 }
    let deck = Deck.cards(with: view.game.specialCards)
    let average = deck.reduce(0) { $0 + strength(of: $1, in: view) } / Double(deck.count)
    let share = Double(cards.count) / Double(view.game.players.count)
    return cards.reduce(share) { $0 + strength(of: $1, in: view) - average }
  }

  /// "Foresight": the own card is unknown, so only the others' cards say something.
  private func chanceOfHiddenCard(in view: SeatView) -> Double {
    let best = view.seats.values.flatMap(\.openCards).map { strength(of: $0, in: view) }.max() ?? 0.5
    return 1 - best
  }

  private func trumpScore(_ trump: Trump, in view: SeatView) -> Double {
    let playerCount = view.game.players.count
    return view.hand.reduce(0) { $0 + strength(of: $1, trump: trump.suit, playerCount: playerCount) }
  }

  private func closest(to expected: Double, in values: [Int]) -> Int? {
    values.min { abs(Double($0) - expected) < abs(Double($1) - expected) }
  }

  /// The card that helps least with the bet: the lowest one while tricks are needed, else the highest.
  private func leastUseful(of cards: [PlayingCard], in view: SeatView) -> PlayingCard? {
    needsTricks(view)
      ? cards.min { strength(of: $0, in: view) < strength(of: $1, in: view) }
      : cards.max { strength(of: $0, in: view) < strength(of: $1, in: view) }
  }

  private func mostUseful(of cards: [PlayingCard], in view: SeatView) -> PlayingCard? {
    needsTricks(view)
      ? cards.max { strength(of: $0, in: view) < strength(of: $1, in: view) }
      : cards.min { strength(of: $0, in: view) < strength(of: $1, in: view) }
  }

  // MARK: - Playing

  private func cardToPlay(from cards: [PlayingCard], in view: SeatView) -> PlayingCard? {
    guard let trick = view.trick, !trick.plays.isEmpty else {
      // Leading: a strong card while tricks are needed, otherwise a weak one.
      return mostUseful(of: cards, in: view)
    }
    let winning = cards.filter { takesTheLead($0, in: trick, view: view) }
    let losing = cards.filter { !winning.contains($0) }
    let isLast = trick.plays.count == view.game.players.count - 1
    if needsTricks(view) {
      // Last to play knows for sure and wins as cheaply as possible.
      let choice = isLast ? leastUseful(of: winning, in: view) : mostUseful(of: winning, in: view)
      return choice ?? leastUseful(of: losing, in: view)
    }
    // Get rid of the highest card that still loses.
    return leastUseful(of: losing, in: view) ?? mostUseful(of: winning, in: view)
  }

  private func takesTheLead(_ card: PlayingCard, in trick: Trick, view: SeatView) -> Bool {
    var played = PlayedCard(seat: view.seat, card: card, copy: card == .special(.vampire) ? view.turnedUp : nil)
    played.declaration = declaration(from: played.possibleDeclarations, in: view)
    var next = trick
    next.plays.append(played)
    return next.strongestSeat(trump: view.trump?.suit) == view.seat
  }

  private func declaration(from declarations: [Declaration], in view: SeatView) -> Declaration? {
    if declarations.contains(.wizard) {
      return needsTricks(view) ? .wizard : .jester
    }
    let trump = view.trump?.suit
    if needsTricks(view), let trump { return declarations.first { $0 == .suit(trump) } }
    // Any suit that is not trump and not asked for hardly ever wins.
    let lead: Suit? = if case .suit(let suit)? = view.trick?.leadSuit { suit } else { nil }
    if needsTricks(view), let lead { return declarations.first { $0 == .suit(lead) } }
    return declarations.first { $0 != trump.map { .suit($0) } && $0 != lead.map { .suit($0) } }
  }
}
