import Foundation
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Guest permissions (decision 4: guests own their values, the host overrides).
///
/// A guest may only send `submitBet` / `submitGot` for their own seat in the current, not finalized round:
/// - `submitBet` only while at least one bet of that round is still missing (before this command) and the
///   Cloud card was not played; with the Canadian rule a dealer who leads alone bets last,
/// - `submitGot` only once every bet is in.
/// Everything else is host-only. The host additionally rejects a bet that makes the bet sum equal the hand size
/// while a bet-sum rule applies (`betSumViolation(in:roundIndex:)`, checked after applying on a copy).
public enum CommandAuthorizer {
  /// Allow-list of command kinds a guest may send at all (own seat, current round). Everything else is host-only.
  public static func isAllowedGuestCommand(
    _ command: GameCommand,
    guestPlayerId: UUID,
    currentRoundIndex: Int
  ) -> Bool {
    switch command {
    case .submitBet(let playerId, let roundIndex, _):
      return playerId == guestPlayerId && roundIndex == currentRoundIndex
    case .submitGot(let playerId, let roundIndex, _):
      return playerId == guestPlayerId && roundIndex == currentRoundIndex
    default:
      return false
    }
  }

  /// Full permission check against the host's current game. `nil` = allowed.
  public static func guestCommandRejection(
    _ command: GameCommand,
    guestPlayerId: UUID,
    game: Game
  ) -> MultiplayerReasonCode? {
    let playerId: UUID
    let roundIndex: Int
    let isBet: Bool
    switch command {
    case .submitBet(let commandPlayerId, let commandRoundIndex, _):
      playerId = commandPlayerId
      roundIndex = commandRoundIndex
      isBet = true
    case .submitGot(let commandPlayerId, let commandRoundIndex, _):
      playerId = commandPlayerId
      roundIndex = commandRoundIndex
      isBet = false
    default:
      // Allow-list: every other command (incl. ones added later) is host-only.
      return .notAuthorized
    }

    guard playerId == guestPlayerId else { return .notYourSeat }
    guard game.hasStarted else { return .gameNotStarted }
    guard roundIndex == game.currentRoundIndex, game.rounds.indices.contains(roundIndex) else {
      return .notCurrentRound
    }
    let round = game.rounds[roundIndex]
    guard !round.isFinalized else { return .roundFinalized }

    let allBetsPresent = round.entries.values.allSatisfy { $0.bet != nil }
    if isBet {
      if allBetsPresent || round.cloudCardResolved {
        return .betsComplete
      }
      if mustBetLast(playerId, in: game, roundIndex: roundIndex) {
        return .betsIncomplete
      }
    } else if !allBetsPresent {
      return .betsIncomplete
    }
    return nil
  }

  /// Game constraints that apply while bidding in the round at `roundIndex`.
  ///
  /// The single place the host derives them from; honours the "first round may add up" house rule.
  public static func applicableGameConstraints(for game: Game, roundIndex: Int) -> [Constraint.GameConstraint] {
    game.gameConstraints(forRoundAt: roundIndex)
  }

  /// Canadian rule: only the leading dealer is restricted, so that bet has to wait for all others; otherwise the last
  /// of the other players would be stopped instead. False as soon as every other bet is in.
  public static func mustBetLast(_ playerId: UUID, in game: Game, roundIndex: Int) -> Bool {
    guard game.rounds.indices.contains(roundIndex) else { return false }
    let round = game.rounds[roundIndex]
    guard playerId == round.dealer,
          applicableGameConstraints(for: game, roundIndex: roundIndex).contains(.leadingDealerMayNotEvenBets)
    else { return false }
    return round.entries.contains { $0.key != playerId && $0.value.bet == nil }
  }

  /// `.betSumEqualsHandSize` when every bet of the round is in, they add up to the hand size and a bet-sum rule
  /// applies (not after a Cloud card). `nil` otherwise.
  public static func betSumViolation(in game: Game, roundIndex: Int) -> MultiplayerReasonCode? {
    guard game.rounds.indices.contains(roundIndex) else { return nil }
    let round = game.rounds[roundIndex]
    let isViolated = applicableGameConstraints(for: game, roundIndex: roundIndex).contains { constraint in
      !constraint.isSatisfied(round: round, players: game.players)
    }
    return isViolated ? .betSumEqualsHandSize(handSize: round.handSize) : nil
  }

  /// Reason code for an error thrown while applying a guest command on the host.
  public static func reasonCode(for error: Error) -> MultiplayerReasonCode {
    guard let domainError = error as? DomainError else { return .internalError }
    if case .roundAlreadyFinalized = domainError { return .roundFinalized }
    if case .invalidBet = domainError { return .invalidValue }
    if case .invalidGot = domainError { return .invalidValue }
    if case .invalidRoundIndex = domainError { return .notCurrentRound }
    if case .unknownPlayerId = domainError { return .seatNotFound }
    if case .entriesDoNotMatchPlayers = domainError { return .seatNotFound }
    return .internalError
  }
}
