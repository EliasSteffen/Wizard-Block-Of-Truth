import Foundation
import WizardDomain

/// A game played with cards on the phones: deals, enforces the rules and writes the results on the score sheet.
///
/// The score sheet (`game`) stays the single source for bets, tricks and points and is only changed with
/// `GameCommand`s. The table adds the cards. It has no clock, network or randomness of its own; every change goes
/// through `apply` and either happens completely or not at all.
public struct CardTable: Hashable, Sendable {
  public private(set) var game: Game
  /// Kept after the round until the next one is dealt, so the last trick can still be shown.
  public private(set) var deal: Deal?

  /// Continues a stored game. Without a matching `deal` the open round starts again from dealing.
  public init(game: Game, deal: Deal? = nil) throws {
    self.game = game
    guard let round = game.currentRound else { return }
    if let deal, deal.matches(game) {
      self.deal = deal
    } else if !round.isFinalized {
      try self.game.apply(.restartRound(roundIndex: game.currentRoundIndex))
    }
  }

  /// Takes both as they are.
  init(unchecked game: Game, deal: Deal?) {
    self.game = game
    self.deal = deal
  }

  // MARK: - State

  public var stage: TableStage {
    guard let round = game.currentRound else { return .notStarted }
    guard !round.isFinalized else { return .finished }
    guard let deal = openDeal else { return .readyToDeal(dealer: round.dealer) }
    if let choice = deal.trumpChoice { return .choosingTrump(choice.seat) }
    if let trick = deal.trick {
      if let last = trick.plays.last, last.needsDeclaration { return .declaring(last.seat) }
      return .playing(seats(from: trick.leader)[trick.plays.count])
    }
    switch deal.followUps.first {
    case .changeBet(let seat):
      return .changingBet(seat)
    case .pass(let cards):
      return .passing(waitingFor: seatOrder.filter { cards[$0] == nil })
    case .exchange(let seat):
      return .exchanging(seat)
    case nil:
      let missing = seats(from: firstBidder(of: round)).filter { round.entries[$0]?.bet == nil }
      return .bidding(waitingFor: game.rules.bidding == .open ? Array(missing.prefix(1)) : missing)
    }
  }

  public func options(for seat: UUID) -> SeatOptions {
    let stage = stage
    guard stage.waitingFor.contains(seat), let round = game.currentRound else { return .nothing }
    let hand = deal?.hands[seat] ?? []
    switch stage {
    case .readyToDeal:
      return .deal
    case .choosingTrump:
      let suits = Suit.allCases.map(\.trump)
      return .chooseTrump(deal?.trumpChoice?.mayPickNone == true ? suits + [.noTrump] : suits)
    case .bidding:
      let forbidden = game.forbiddenBet(for: seat, inRoundAt: game.currentRoundIndex)
      return .bet((0...round.handSize).filter { $0 != forbidden })
    case .playing:
      return .play(deal?.trick?.playableCards(from: hand) ?? [])
    case .declaring:
      return .declare(deal?.trick?.plays.last?.possibleDeclarations ?? [])
    case .changingBet:
      let bet = round.entries[seat]?.bet ?? 0
      return .changeBet([bet - 1, bet + 1].filter { (0...round.handSize).contains($0) })
    case .passing:
      return .pass(hand)
    case .exchanging:
      // Nobody takes back the Witch itself, and a Vampire that copied her counts as her.
      let plays = deal?.completedTricks.last?.trick.plays ?? []
      return .exchange(give: hand, take: plays.filter { $0.effect != .witch }.map(\.card))
    case .notStarted, .finished:
      return .nothing
    }
  }

  public var moment: TableMoment {
    TableMoment(round: game.currentRoundIndex, trick: openDeal?.completedTricks.count ?? 0)
  }

  /// The deal of the round being played; `nil` between rounds.
  private var openDeal: Deal? {
    guard let deal, deal.roundIndex == game.currentRoundIndex, game.currentRound?.isFinalized == false else { return nil }
    return deal
  }

  // MARK: - Actions

  public mutating func start(dealer: UUID, rules: GameRules) throws {
    guard GameMode.cardPlay.playerCounts.contains(game.players.count) else {
      throw DomainError.invalidPlayerCount(game.players.count)
    }
    var next = game
    try next.setRules(rules)
    try next.apply(.startNewGame(startingDealer: dealer))
    game = next
  }

  /// Names and profile links, and the order before the start. Ignored for other seats or a new order later on.
  public mutating func setPlayers(_ players: [Player]) {
    let ids = players.map(\.id)
    guard game.hasStarted ? ids == seatOrder : Set(ids) == Set(seatOrder) else { return }
    game.players = players
  }

  /// `moment` says which decision the player had in front of them (`SeatView.moment`).
  public mutating func apply(
    _ action: SeatAction, by seat: UUID, at moment: TableMoment, shuffler: some DeckShuffling
  ) throws {
    guard moment == self.moment else { throw CardPlayError.outdated }
    try apply(action, by: seat, shuffler: shuffler)
  }

  public mutating func apply(_ action: SeatAction, by seat: UUID, shuffler: some DeckShuffling) throws {
    try check(action, by: seat)
    var next = self
    try next.perform(action, by: seat, shuffler: shuffler)
    self = next
  }

  private func check(_ action: SeatAction, by seat: UUID) throws {
    guard seatOrder.contains(seat) else { throw CardPlayError.unknownSeat }
    let options = options(for: seat)
    guard !options.allows(action) else { return }
    switch (options, action) {
    case (.play, .play(let card)):
      throw deal?.hands[seat]?.contains(card) == true ? CardPlayError.mustFollowSuit : .cardNotInHand
    case (.chooseTrump, .chooseTrump), (.bet, .bet), (.declare, .declare), (.changeBet, .changeBet), (.pass, .pass),
      (.exchange, .exchange):
      throw CardPlayError.notAllowed
    default:
      throw CardPlayError.notYourTurn
    }
  }

  private mutating func perform(_ action: SeatAction, by seat: UUID, shuffler: some DeckShuffling) throws {
    switch action {
    case .deal:
      try dealRound(shuffler: shuffler)
    case .chooseTrump(let trump):
      deal?.trump = trump
      deal?.trumpChoice = nil
      deal?.trumpChooser = seat
    case .bet(let bet):
      try game.apply(.submitBet(playerId: seat, roundIndex: game.currentRoundIndex, bet: bet))
    case .play(let card):
      play(card, by: seat)
    case .declare(let declaration):
      deal?.trick?.declareLastPlay(declaration)
    case .changeBet(let bet):
      if let last = deal?.completedTricks.indices.last {
        let old = game.currentRound?.entries[seat]?.bet
        deal?.completedTricks[last].betChange = CompletedTrick.BetChange(seat: seat, old: old, new: bet)
      }
      try game.apply(.submitBet(playerId: seat, roundIndex: game.currentRoundIndex, bet: bet))
      try game.apply(.markCloudCardResolved(roundIndex: game.currentRoundIndex))
      deal?.followUps.removeFirst()
    case .pass(let card):
      pass(card, by: seat)
    case .exchange(let give, let take):
      exchange(give: give, take: take, by: seat)
    }
    try advance()
  }

  private mutating func dealRound(shuffler: some DeckShuffling) throws {
    guard let round = game.currentRound else { return }
    deal = Deal(
      roundIndex: game.currentRoundIndex,
      handSize: round.handSize,
      seats: seats(from: firstBidder(of: round)),
      dealer: round.dealer,
      deck: shuffler.shuffled(Deck.cards(with: game.specialCards))
    )
  }

  private mutating func play(_ card: PlayingCard, by seat: UUID) {
    guard var deal else { return }
    deal.remove(card, seat: seat)
    var played = PlayedCard(seat: seat, card: card)
    if card == .special(.vampire) {
      if deal.turnedUp == .special(.werewolf), let next = deal.reserve {
        deal.turnedUp = next
        deal.reserve = nil
        deal.settleTrump(chooser: seat)
      }
      played.copy = deal.turnedUp
    }
    deal.trick?.plays.append(played)
    self.deal = deal
  }

  private mutating func pass(_ card: PlayingCard, by seat: UUID) {
    guard var deal, case .pass(var cards)? = deal.followUps.first else { return }
    deal.remove(card, seat: seat)
    cards[seat] = card
    if cards.count == seatOrder.count {
      for (index, giver) in seatOrder.enumerated() {
        guard let card = cards[giver] else { continue }
        deal.take(card, seat: seatOrder[(index + 1) % seatOrder.count])
      }
      deal.followUps.removeFirst()
    } else {
      deal.followUps[0] = .pass(cards)
    }
    self.deal = deal
  }

  private mutating func exchange(give: PlayingCard, take: PlayingCard, by seat: UUID) {
    guard var deal, let last = deal.completedTricks.indices.last else { return }
    deal.remove(give, seat: seat)
    deal.take(take, seat: seat)
    deal.completedTricks[last].exchange = CompletedTrick.Exchange(seat: seat, gave: give, took: take)
    deal.followUps.removeFirst()
    self.deal = deal
  }

  // MARK: - What happens by itself

  /// Does everything that follows without a player deciding.
  private mutating func advance() throws {
    while try advanceOneStep() {}
  }

  /// `false` once a player has to decide, or the round is over.
  private mutating func advanceOneStep() throws -> Bool {
    guard let round = game.currentRound, let deal = openDeal, deal.trumpChoice == nil else { return false }
    if round.trump != deal.trump {
      try game.apply(.setTrump(roundIndex: deal.roundIndex, trump: deal.trump))
      return true
    }
    if let trick = deal.trick {
      if trick.plays.last?.needsDeclaration == true { return false }
      if trick.plays.count == seatOrder.count {
        try complete(trick)
        return true
      }
      // In a "Foresight" round nobody sees their own card, and there is only one to play.
      let seat = seats(from: trick.leader)[trick.plays.count]
      guard game.isForesightRound(at: deal.roundIndex), let card = deal.hands[seat]?.first else { return false }
      play(card, by: seat)
      return true
    }
    guard let last = deal.completedTricks.last else {
      guard round.areAllBetsPlaced else { return false }
      let leader = firstBidder(of: round)
      self.deal?.trick = Trick(leader: leader)
      return true
    }
    guard deal.followUps.isEmpty else { return false }
    if deal.areHandsEmpty {
      try finishRound(deal)
      return false
    }
    self.deal?.trick = Trick(leader: last.nextLeader)
    return true
  }

  /// Decides the trick and queues what its special cards ask for: Cloud, Juggler, then the Witch.
  private mutating func complete(_ trick: Trick) throws {
    guard var deal else { return }
    let completed = CompletedTrick(trick: trick, trump: deal.trump?.suit)
    deal.trick = nil
    deal.completedTricks.append(completed)
    if let winner = completed.winner {
      if trick.contains(effect: .cloud) { deal.followUps.append(.changeBet(winner)) }
    } else {
      try game.apply(.setBombPlayed(roundIndex: deal.roundIndex, played: true))
    }
    if !deal.areHandsEmpty {
      if trick.contains(effect: .juggler) { deal.followUps.append(.pass([:])) }
      if let witch = trick.plays.first(where: { $0.effect == .witch }) { deal.followUps.append(.exchange(witch.seat)) }
    }
    self.deal = deal
  }

  private mutating func finishRound(_ deal: Deal) throws {
    for seat in seatOrder {
      try game.apply(.submitGot(playerId: seat, roundIndex: deal.roundIndex, got: deal.wonTricks(of: seat)))
    }
    // The Witch can pick the Bomb up again. The score sheet only knows a rule for one, so the table vouches for two.
    try game.apply(.finalizeCurrentRound(roundConstraints: deal.bombedTricks > 1 ? [] : nil))
  }

  // MARK: - Seats

  private var seatOrder: [UUID] { game.players.map(\.id) }

  /// Everyone clockwise, beginning with `seat`.
  private func seats(from seat: UUID) -> [UUID] {
    let index = seatOrder.firstIndex(of: seat) ?? 0
    return Array(seatOrder[index...] + seatOrder[..<index])
  }

  /// Left of the dealer: gets the first card, bets first and leads the first trick.
  private func firstBidder(of round: Round) -> UUID {
    game.playersInBettingOrder(for: round).first?.id ?? round.dealer
  }
}

extension Deal {
  /// Whether this deal belongs to the open round of `game`, or to the round finished just before.
  fileprivate func matches(_ game: Game) -> Bool {
    guard game.rounds.indices.contains(roundIndex), Set(hands.keys) == Set(game.players.map(\.id)) else { return false }
    let round = game.rounds[roundIndex]
    let cardCount = round.handSize * game.players.count
    if round.isFinalized {
      let isLatest = game.isFinished || roundIndex == game.currentRoundIndex - 1
      return isLatest && completedTricks.count == round.handSize
    }
    var known = hands.values.reduce(0) { $0 + $1.count } + completedTricks.count * game.players.count
    known += trick?.plays.count ?? 0
    if case .pass(let cards)? = followUps.first { known += cards.count }
    let isBidding = trick == nil && completedTricks.isEmpty
    return roundIndex == game.currentRoundIndex && known == cardCount && isBidding != round.areAllBetsPlaced
  }
}
