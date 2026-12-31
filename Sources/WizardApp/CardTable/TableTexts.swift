import Foundation
import WizardCardPlay
import WizardDomain

/// Everything the card table says.
enum TableTexts {
  static func name(of seat: UUID, in view: SeatView) -> String {
    view.game.players.first { $0.id == seat }?.name ?? AppText.string("UI.Common.EmptyValue", fallback: "—")
  }

  // MARK: - Cards

  static func name(of card: PlayingCard) -> String {
    switch card {
    case .number(let suit, let value):
      return "\(suit.trump.name) \(value)"
    case .wizard:
      return AppText.string("UI.Card.Wizard", fallback: "Wizard")
    case .jester:
      return AppText.string("UI.Card.Jester", fallback: "Jester")
    case .special(let card):
      return RuleTexts.title(of: card)
    }
  }

  /// What the corner of a card says: its value, or the letter of a Wizard or Jester. `nil` for special cards without a
  /// value.
  static func index(of card: PlayingCard) -> String? {
    switch card {
    case .number(_, let value):
      return "\(value)"
    case .wizard:
      return AppText.string("UI.Card.Wizard.Index", fallback: "W")
    case .jester:
      return AppText.string("UI.Card.Jester.Index", fallback: "J")
    case .special(.juggler):
      return "7½"
    case .special(.cloud):
      return "9¾"
    case .special:
      return nil
    }
  }

  static func explanation(of card: PlayingCard) -> String {
    switch card {
    case .number:
      return AppText.string(
        "UI.Card.Number.Explanation",
        fallback: "The highest card of the suit led wins the trick, but trump beats every other suit. If you have the suit led, you must play it."
      )
    case .wizard:
      return AppText.string(
        "UI.Card.Wizard.Explanation",
        fallback: "Beats every number, trump too. With several Wizards, the first one wins. You may always play it."
      )
    case .jester:
      return AppText.string(
        "UI.Card.Jester.Explanation",
        fallback: "Loses to every number. If there are only Jesters, the first one wins. You may always play it."
      )
    case .special(let card):
      return RuleTexts.explanation(of: card)
    }
  }

  /// The cards of a hand that are more than a number, each kind once.
  static func cardsToExplain(in hand: [PlayingCard]) -> [PlayingCard] {
    var names: Set<String> = []
    return hand.filter { $0.number == nil && names.insert(name(of: $0)).inserted }
  }

  static func name(of declaration: Declaration) -> String {
    switch declaration {
    case .suit(let suit):
      return suit.trump.name
    case .wizard:
      return AppText.string("UI.Card.Wizard", fallback: "Wizard")
    case .jester:
      return AppText.string("UI.Card.Jester", fallback: "Jester")
    }
  }

  /// A card on the table with what its player made of it: "Vampire (Red 7)", "Juggler (Blue)".
  static func name(of play: PlayedCard) -> String {
    let details = [play.copy.map { name(of: $0) }, play.declaration.map { name(of: $0) }].compactMap { $0 }
    let card = name(of: play.card)
    return details.isEmpty ? card : "\(card) (\(details.joined(separator: ", ")))"
  }

  // MARK: - Turns

  /// Whose turn it is and what they have to do.
  static func prompt(for view: SeatView) -> String {
    let waitingFor = view.stage.waitingFor
    if waitingFor.contains(view.seat) { return ownPrompt(for: view) }
    let names = AppText.list(waitingFor.map { name(of: $0, in: view) })
    switch view.stage {
    case .readyToDeal:
      return AppText.format("UI.CardTable.Turn.Deals", fallback: "%@ deals.", names)
    case .choosingTrump:
      return AppText.format("UI.CardTable.Turn.ChoosesTrump", fallback: "%@ picks the trump suit.", names)
    case .playing:
      return AppText.format("UI.CardTable.Turn.Plays", fallback: "It’s %@’s turn.", names)
    case .bidding, .declaring, .changingBet, .passing, .exchanging:
      return AppText.format("UI.CardTable.Turn.Waiting", fallback: "Waiting for %@", names)
    case .notStarted, .finished:
      return ""
    }
  }

  private static func ownPrompt(for view: SeatView) -> String {
    switch view.stage {
    case .readyToDeal:
      return AppText.string("UI.CardTable.You.Deal", fallback: "You deal.")
    case .choosingTrump:
      return AppText.string("UI.CardTable.You.ChooseTrump", fallback: "Pick the trump suit.")
    case .bidding:
      return AppText.string("UI.CardTable.You.Bet", fallback: "How many tricks will you win?")
    case .playing:
      return AppText.string("UI.CardTable.You.Play", fallback: "Your turn")
    case .declaring:
      let card = view.trick?.plays.last.map { name(of: $0.effectiveCard) } ?? ""
      return AppText.format("UI.CardTable.You.Declare", fallback: "%@: what is it?", card)
    case .changingBet:
      return AppText.string(
        "UI.CardTable.You.ChangeBet",
        fallback: "You won the trick with the Cloud. Change your bet by one."
      )
    case .passing:
      return AppText.format(
        "UI.CardTable.You.Pass",
        fallback: "Juggler: pick a card for %@.",
        nextPlayer(after: view.seat, in: view.game)?.name ?? ""
      )
    case .exchanging:
      return AppText.string(
        "UI.CardTable.You.Exchange",
        fallback: "Witch: pick a card from your hand and the card of the trick you want for it."
      )
    case .notStarted, .finished:
      return ""
    }
  }

  static func nextPlayer(after seat: UUID, in game: Game) -> Player? {
    guard let index = game.players.firstIndex(where: { $0.id == seat }) else { return nil }
    return game.players[(index + 1) % game.players.count]
  }

  /// The button that sends the picked card or number.
  static func confirmTitle(for options: SeatOptions, selection: TableSelection) -> String {
    switch options {
    case .play:
      guard let card = selection.handCard else {
        return AppText.string("UI.CardTable.PickCard", fallback: "Pick a card")
      }
      return AppText.format("UI.CardTable.PlayCard", fallback: "Play %@", name(of: card))
    case .pass:
      return AppText.string("UI.CardTable.PassCard", fallback: "Pass the card")
    case .exchange:
      return AppText.string("UI.CardTable.Exchange", fallback: "Swap")
    case .bet:
      guard let bet = selection.bet else {
        return AppText.string("UI.CardTable.PickBet", fallback: "Pick a number")
      }
      return AppText.format("UI.CardTable.Bet", fallback: "Bet %lld", bet)
    case .nothing, .deal, .chooseTrump, .declare, .changeBet:
      return ""
    }
  }

  // MARK: - What happened

  static func result(of trick: CompletedTrick, in view: SeatView) -> String {
    guard let winner = trick.winner else {
      return AppText.string("UI.CardTable.Trick.Bomb", fallback: "Bomb: nobody wins this trick.")
    }
    if winner == view.seat {
      return AppText.string("UI.CardTable.Trick.Yours", fallback: "Your trick")
    }
    return AppText.format("UI.CardTable.Trick.Won", fallback: "%@ wins the trick", name(of: winner, in: view))
  }

  /// What the trump of the round means.
  static func explanation(of trump: Trump) -> String {
    trump == .noTrump
      ? AppText.string("UI.CardTable.Trump.None", fallback: "No suit beats the others in this round.")
      : AppText.format("UI.CardTable.Trump.Beats", fallback: "%@ beats every other suit.", trump.name)
  }

  /// "Merlin plays Red 7."
  static func news(of play: PlayedCard, in view: SeatView) -> String {
    play.seat == view.seat
      ? AppText.format("UI.CardTable.News.YouPlayed", fallback: "You play %@.", name(of: play))
      : AppText.format(
        "UI.CardTable.News.Played",
        fallback: "%1$@ plays %2$@.",
        name(of: play.seat, in: view),
        name(of: play)
      )
  }

  /// Swaps everybody at the table would see.
  static func swapNote(for view: SeatView) -> String? {
    if let exchange = view.lastTrick?.exchange, view.trick?.plays.isEmpty == true {
      return AppText.format(
        "UI.CardTable.Note.Witch",
        fallback: "Witch: %1$@ took %2$@ and left %3$@.",
        name(of: exchange.seat, in: view),
        name(of: exchange.took),
        name(of: exchange.gave)
      )
    }
    if let swap = view.werewolfSwap, view.lastTrick == nil {
      return AppText.format(
        "UI.CardTable.Note.Werewolf",
        fallback: "%1$@ swapped the Werewolf for %2$@.",
        name(of: swap.seat, in: view),
        name(of: swap.took)
      )
    }
    return nil
  }

  /// How close the own bet is. `missing`: tricks still to win, negative with too many.
  static func progress(missing: Int) -> String {
    if missing == 0 {
      return AppText.string("UI.CardTable.Progress.Exact", fallback: "Right on your bet")
    }
    return missing > 0
      ? AppText.format("UI.CardTable.Progress.Missing", fallback: "%lld to go", missing)
      : AppText.format("UI.CardTable.Progress.TooMany", fallback: "%lld too many", -missing)
  }

  /// "Round 3 of 15" for the round on the table, also while its result is shown.
  static func title(for view: SeatView) -> String {
    AppText.format(
      "UI.GameSession.RoundTitle",
      fallback: "Round %1$lld of %2$lld",
      view.roundIndex + 1,
      view.game.totalRoundsPlanned
    )
  }
}
