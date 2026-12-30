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
  public let werewolfSwap: Deal.Swap?
  /// The trick being played.
  public let trick: Trick?
  /// The one before.
  public let lastTrick: CompletedTrick?

  /// The round on the table with its bets.
  public var round: Round? {
    game.rounds.indices.contains(roundIndex) ? game.rounds[roundIndex] : nil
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
      werewolfSwap: deal?.swap,
      trick: deal?.trick,
      lastTrick: deal?.completedTricks.last
    )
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
