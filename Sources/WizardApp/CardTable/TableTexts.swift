import Foundation
import WizardCardPlay
import WizardDomain

/// Everything the card table says.
enum TableTexts {
  static func name(of seat: UUID, in view: SeatView) -> String {
    view.game.players.first { $0.id == seat }?.name ?? AppText.string("UI.Common.EmptyValue", fallback: "—")
  }

  /// "You" for the person holding this phone, otherwise the name.
  static func label(of player: Player, in view: SeatView) -> String {
    player.id == view.seat ? AppText.string("UI.GuestWaiting.You", fallback: "You") : player.name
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

  /// What the corner of a card says: the value it counts as, otherwise the first letter of its name.
  static func index(of card: PlayingCard) -> String {
    switch card {
    case .number(_, let value):
      return "\(value)"
    case .special(.juggler):
      return "7½"
    case .special(.cloud):
      return "9¾"
    case .wizard, .jester, .special:
      return String(name(of: card).prefix(1))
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

  /// What the player has to decide, apart from playing a card. Whose turn it is can be seen at the seats.
  static func prompt(for view: SeatView) -> String? {
    guard view.stage.waitingFor.contains(view.seat) else { return nil }
    switch view.stage {
    case .choosingTrump:
      return AppText.string("UI.CardTable.You.ChooseTrump", fallback: "Pick the trump suit.")
    case .bidding:
      return AppText.string("UI.CardTable.You.Bet", fallback: "How many tricks will you win?")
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
    case .notStarted, .readyToDeal, .playing, .finished:
      return nil
    }
  }

  static func nextPlayer(after seat: UUID, in game: Game) -> Player? {
    guard let index = game.players.firstIndex(where: { $0.id == seat }) else { return nil }
    return game.players[(index + 1) % game.players.count]
  }

  /// The button that sends the picked card.
  static func confirmTitle(for options: SeatOptions) -> String {
    switch options {
    case .pass:
      return AppText.string("UI.CardTable.PassCard", fallback: "Pass the card")
    case .exchange:
      return AppText.string("UI.CardTable.Exchange", fallback: "Swap")
    case .nothing, .deal, .chooseTrump, .bet, .play, .declare, .changeBet:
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

  /// How the round got its trump, if the turned-up card left it to a player.
  static func trumpNote(for view: SeatView) -> String? {
    guard view.stage.isBeforeFirstTrick else { return nil }
    var sentences: [String] = []
    if let swap = view.werewolfSwap {
      sentences.append(
        swap.seat == view.seat
          ? AppText.format(
            "UI.CardTable.Note.YourWerewolf", fallback: "You swapped the Werewolf for %@.", name(of: swap.took)
          )
          : AppText.format(
            "UI.CardTable.Note.Werewolf",
            fallback: "%1$@ swapped the Werewolf for %2$@.",
            name(of: swap.seat, in: view),
            name(of: swap.took)
          )
      )
    }
    if case .choosingTrump(let seat) = view.stage, seat != view.seat {
      sentences.append(
        AppText.format("UI.CardTable.Turn.ChoosesTrump", fallback: "%@ picks the trump suit.", name(of: seat, in: view))
      )
    } else if let chooser = view.trumpChooser, chooser != view.seat, let trump = view.trump {
      let name = name(of: chooser, in: view)
      sentences.append(
        trump == .noTrump
          ? AppText.format("UI.CardTable.Trump.ChosenNone", fallback: "%@ picked no trump.", name)
          : AppText.format("UI.CardTable.Trump.Chosen", fallback: "%1$@ picked %2$@ as trump.", name, trump.name)
      )
    }
    return sentences.isEmpty ? nil : sentences.joined(separator: " ")
  }

  /// The swap of the last trick, which everybody at the table would see.
  static func witchNote(for view: SeatView) -> String? {
    guard let exchange = view.lastTrick?.exchange, view.trick?.plays.isEmpty == true else { return nil }
    if exchange.seat == view.seat {
      return AppText.format(
        "UI.CardTable.Note.YourWitch",
        fallback: "Witch: you took %1$@ and left %2$@.",
        name(of: exchange.took),
        name(of: exchange.gave)
      )
    }
    return AppText.format(
      "UI.CardTable.Note.Witch",
      fallback: "Witch: %1$@ took %2$@ and left %3$@.",
      name(of: exchange.seat, in: view),
      name(of: exchange.took),
      name(of: exchange.gave)
    )
  }

  /// What the Cloud made someone else do with their bet. Stays until the next card is played.
  static func cloudNote(for view: SeatView) -> String? {
    guard let change = view.betChange, change.seat != view.seat else { return nil }
    let name = name(of: change.seat, in: view)
    guard let old = change.old, let new = change.new else {
      return AppText.format("UI.CardTable.Note.SecretCloud", fallback: "Cloud: %@ changes the secret bet by one.", name)
    }
    return AppText.format(
      "UI.CardTable.Note.Cloud", fallback: "Cloud: %1$@ now bets %2$lld instead of %3$lld.", name, new, old
    )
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
