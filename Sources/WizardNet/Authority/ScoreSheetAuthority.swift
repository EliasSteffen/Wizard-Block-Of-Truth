import Foundation
import WizardDomain

/// A game with real cards: everyone enters their own values on a shared score sheet.
@MainActor
public final class ScoreSheetAuthority: SessionAuthority {
  public private(set) var game: Game

  public init(game: Game) {
    self.game = game
  }

  public var requiredCapability: SessionCapability? { nil }
  public var computerSeats: Set<UUID> { [] }
  public var needsEverySeatTaken: Bool { false }

  public func start(dealer: UUID, rules: GameRules) throws {
    var updated = game
    try updated.setRules(rules)
    try updated.apply(.startNewGame(startingDealer: dealer))
    game = updated
  }

  public func setPlayers(_ players: [Player]) {
    game.players = players
  }

  public func apply(_ commands: [GameCommand], validate: ((Game) throws -> Void)?) throws {
    var updated = game
    for command in commands {
      try updated.apply(command)
    }
    try validate?(updated)
    game = updated
  }

  public func handle(_ request: SeatRequest, from seat: UUID) throws(SeatRequestRejection) {
    guard case .command(let command) = request else {
      throw SeatRequestRejection(.notAuthorized, detail: "This is no card table.")
    }
    if let code = CommandAuthorizer.guestCommandRejection(command, guestPlayerId: seat, game: game) {
      throw SeatRequestRejection(code, detail: "Command not permitted.")
    }
    var updated = game
    do {
      try updated.apply(command)
    } catch {
      throw SeatRequestRejection(CommandAuthorizer.reasonCode(for: error), detail: String(describing: error))
    }
    if case .submitBet(_, let roundIndex, _) = command,
       let violation = CommandAuthorizer.betSumViolation(in: updated, roundIndex: roundIndex) {
      throw SeatRequestRejection(violation, detail: "Bets may not add up to the hand size.")
    }
    game = updated
  }

  public func snapshot(for seat: UUID) -> SessionSnapshot {
    .scoreSheet(game)
  }

  public func connectedSeatsDidChange(_ seats: Set<UUID>) -> Bool {
    false
  }
}
