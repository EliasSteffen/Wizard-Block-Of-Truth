import Foundation
import WizardDomain

/// The table as one player sees it. This is all a phone ever gets, the host's own screen included; what is not in
/// here can't be peeked at.
public struct SeatView: Hashable, Codable, Sendable {
  /// What everyone can see of a player.
  public struct PublicSeat: Hashable, Codable, Sendable {
    public let cardCount: Int
    public let wonTricks: Int
    /// The bet itself may still be secret, see `SeatView.game`.
    public let hasBet: Bool
    /// The cards on this player's forehead in a "Foresight" round.
    public let openCards: [PlayingCard]
  }

  public let seat: UUID
  /// The score sheet, without bets that are still secret.
  public let game: Game
  /// The round whose cards are shown. Stays on the finished round until the next one is dealt.
  public let roundIndex: Int
  public let moment: TableMoment
  public let stage: TableStage
  public let options: SeatOptions
  /// Empty in a "Foresight" round: the player does not know their own card.
  public let hand: [PlayingCard]
  public let seats: [UUID: PublicSeat]
  public let turnedUp: PlayingCard?
  public let trump: Trump?
  /// Who picked it; `nil` when the turned-up card decided.
  public let trumpChooser: UUID?
  public let werewolfSwap: Deal.Swap?
  /// The trick being played.
  public let trick: Trick?
  /// The one before.
  public let lastTrick: CompletedTrick?

  /// The round on the table with its bets.
  public var round: Round? {
    game.rounds.indices.contains(roundIndex) ? game.rounds[roundIndex] : nil
  }

  /// Who leads the next trick, until its first card is played. For the first trick that is also who bets first.
  public var beginner: UUID? {
    switch stage {
    case .choosingTrump, .bidding:
      return round.flatMap { game.playersInBettingOrder(for: $0).first?.id }
    case .playing(let seat):
      return trick?.plays.isEmpty == true ? seat : nil
    case .notStarted, .readyToDeal, .declaring, .changingBet, .passing, .exchanging, .finished:
      return nil
    }
  }

  /// Who changed their bet because of the Cloud in the last trick, until the next card is played.
  public var betChange: CompletedTrick.BetChange? {
    trick?.plays.isEmpty == false ? nil : lastTrick?.betChange
  }

  /// Tricks the player still needs for their bet; negative with too many. `nil` before the bet.
  public var missingTricks: Int? {
    guard let bet = round?.entries[seat]?.bet else { return nil }
    return bet - (seats[seat]?.wonTricks ?? 0)
  }
}

extension CardTable {
  /// The only way to look at the table from outside. Leaves out everything `seat` may not know.
  public func view(for seat: UUID) -> SeatView {
    let isForesight = deal.map { game.isForesightRound(at: $0.roundIndex) } ?? false
    var seats: [UUID: SeatView.PublicSeat] = [:]
    for player in game.players {
      let hand = deal?.hands[player.id] ?? []
      seats[player.id] = SeatView.PublicSeat(
        cardCount: hand.count,
        wonTricks: deal?.wonTricks(of: player.id) ?? 0,
        hasBet: (deal.map { game.rounds[$0.roundIndex] } ?? game.currentRound)?.entries[player.id]?.bet != nil,
        openCards: isForesight && player.id != seat ? hand : []
      )
    }
    return SeatView(
      seat: seat,
      game: game.hidingSecretBets(from: seat),
      roundIndex: deal?.roundIndex ?? game.currentRoundIndex,
      moment: moment,
      stage: stage,
      options: options(for: seat),
      hand: isForesight ? [] : deal?.hands[seat] ?? [],
      seats: seats,
      turnedUp: deal?.turnedUp,
      trump: deal?.trump,
      trumpChooser: deal?.trumpChooser,
      werewolfSwap: deal?.swap,
      trick: deal?.trick,
      lastTrick: lastTrick(for: seat)
    )
  }

  private func lastTrick(for seat: UUID) -> CompletedTrick? {
    guard let deal, var last = deal.completedTricks.last else { return nil }
    if last.betChange?.seat != seat, !game.areBetsRevealed(inRoundAt: deal.roundIndex) {
      last.betChange?.old = nil
      last.betChange?.new = nil
    }
    return last
  }
}

extension Game {
  fileprivate func hidingSecretBets(from seat: UUID) -> Game {
    guard !areBetsRevealed(inRoundAt: currentRoundIndex), rounds.indices.contains(currentRoundIndex) else { return self }
    var copy = self
    for player in players where player.id != seat {
      copy.rounds[currentRoundIndex].entries[player.id]?.bet = nil
    }
    return copy
  }
}
