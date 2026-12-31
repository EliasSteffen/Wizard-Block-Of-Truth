import Foundation
import WizardDomain

/// The cards of one round. Holds every hand, so it never leaves the host's phone: players get a `SeatView`.
public struct Deal: Hashable, Codable, Sendable {
  /// The Werewolf's owner swapped it for the turned-up card. Everybody sees that at the table.
  public struct Swap: Hashable, Codable, Sendable {
    public let seat: UUID
    public let took: PlayingCard
  }

  struct TrumpChoice: Hashable, Codable, Sendable {
    let seat: UUID
    let mayPickNone: Bool
  }

  /// Something a special card asks for after its trick.
  enum FollowUp: Hashable, Codable, Sendable {
    case changeBet(UUID)
    /// Cards already laid down for the next player.
    case pass([UUID: PlayingCard])
    case exchange(UUID)
  }

  public let roundIndex: Int
  var hands: [UUID: [PlayingCard]]
  /// The card next to the deck that decides about trump.
  public internal(set) var turnedUp: PlayingCard?
  /// Next card of the deck. Only kept when a Vampire might have to turn it up in place of the Werewolf.
  var reserve: PlayingCard?
  var swap: Swap?
  /// `nil` until it is settled for the first time.
  var trump: Trump?
  var trumpChoice: TrumpChoice?
  /// Who picked the trump, if the turned-up card left it to a player.
  var trumpChooser: UUID?
  var trick: Trick?
  var completedTricks: [CompletedTrick] = []
  /// Still to be done before the next trick, in order.
  var followUps: [FollowUp] = []

  /// Deals one card at a time, beginning with the first of `seats`; `deck` starts with the top card.
  init(roundIndex: Int, handSize: Int, seats: [UUID], dealer: UUID, deck: [PlayingCard]) {
    self.roundIndex = roundIndex
    var hands: [UUID: [PlayingCard]] = [:]
    for (index, seat) in seats.enumerated() {
      let cards = stride(from: index, to: min(handSize * seats.count, deck.count), by: seats.count).map { deck[$0] }
      hands[seat] = cards.sortedForHand
    }
    self.hands = hands

    var rest = deck.dropFirst(handSize * seats.count)
    turnedUp = rest.popFirst()
    if deck.contains(.special(.vampire)), deck.contains(.special(.werewolf)) {
      reserve = rest.first
    }

    if let turnedUp, let owner = seats.first(where: { hands[$0]?.contains(.special(.werewolf)) == true }) {
      self.hands[owner]?.removeAll { $0 == .special(.werewolf) }
      take(turnedUp, seat: owner)
      swap = Swap(seat: owner, took: turnedUp)
      self.turnedUp = .special(.werewolf)
      trumpChoice = TrumpChoice(seat: owner, mayPickNone: true)
    } else {
      settleTrump(chooser: dealer)
    }
  }

  func wonTricks(of seat: UUID) -> Int {
    completedTricks.count { $0.winner == seat }
  }

  var bombedTricks: Int {
    completedTricks.count { $0.winner == nil }
  }

  var areHandsEmpty: Bool {
    hands.values.allSatisfy(\.isEmpty)
  }

  mutating func take(_ card: PlayingCard, seat: UUID) {
    hands[seat] = ((hands[seat] ?? []) + [card]).sortedForHand
  }

  mutating func remove(_ card: PlayingCard, seat: UUID) {
    hands[seat]?.removeAll { $0 == card }
  }

  /// Reads the trump off the turned-up card, or asks `chooser` when the card leaves it to a player.
  mutating func settleTrump(chooser: UUID) {
    trumpChooser = nil
    guard let turnedUp else {
      trump = .noTrump
      return
    }
    if turnedUp.letsPlayerChooseTrump {
      trumpChoice = TrumpChoice(seat: chooser, mayPickNone: false)
    } else {
      trump = turnedUp.number?.suit.trump ?? .noTrump
    }
  }
}

extension [PlayingCard] {
  /// Suits together from low to high, then Wizards, Jesters and special cards.
  var sortedForHand: [PlayingCard] {
    func order(_ card: PlayingCard) -> Int {
      func suitIndex(_ suit: Suit) -> Int { Suit.allCases.firstIndex(of: suit) ?? 0 }
      switch card {
      case .number(let suit, let value):
        return suitIndex(suit) * 20 + value
      case .wizard(let suit):
        return 100 + suitIndex(suit)
      case .jester(let suit):
        return 110 + suitIndex(suit)
      case .special(let special):
        return 120 + (SpecialCard.allCases.firstIndex(of: special) ?? 0)
      }
    }
    return sorted { order($0) < order($1) }
  }
}
