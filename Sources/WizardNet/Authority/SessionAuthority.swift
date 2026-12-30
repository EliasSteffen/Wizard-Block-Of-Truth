import Foundation
import WizardCardPlay
import WizardDomain

/// Decides about the game behind a hosted session: what a seat may do and what it gets to see. `HostSessionService`
/// takes care of everything else (connections, seats, tokens, sending).
///
/// Calls either succeed completely or throw and change nothing. The service reports and sends the new state.
@MainActor
public protocol SessionAuthority: AnyObject {
  var game: Game { get }
  /// A guest's app has to know this to take part; `nil` when every app with this protocol version can.
  var requiredCapability: SessionCapability? { get }
  /// Seats played by the computer. No guest can take them.
  var computerSeats: Set<UUID> { get }
  /// The game can't start while a seat has neither a phone nor the computer.
  var needsEverySeatTaken: Bool { get }

  func start(dealer: UUID, rules: GameRules) throws
  /// Names, profile links and (before the start) the order. Always the same seats.
  func setPlayers(_ players: [Player])
  /// Score sheet changes by the host, all or nothing.
  func apply(_ commands: [GameCommand], validate: ((Game) throws -> Void)?) throws
  /// A request from a seat, no matter which phone it comes from.
  func handle(_ request: SeatRequest, from seat: UUID) throws(SeatRequestRejection)
  /// The state as `seat` may see it.
  func snapshot(for seat: UUID) -> SessionSnapshot
  /// Which seats have a phone in the session right now. True when players have to be told.
  func connectedSeatsDidChange(_ seats: Set<UUID>) -> Bool
}

/// Something a guest's app must be able to do beyond the protocol version. Sent with `hello`, so older apps are only
/// kept out of the sessions they can't show.
public enum SessionCapability: String, Sendable, CaseIterable {
  case cardPlay
}

public enum SeatRequest: Hashable, Sendable {
  /// Score sheet: enter a value.
  case command(GameCommand)
  /// Card table: a move, and the decision it was meant for.
  case action(SeatAction, at: TableMoment)
}

public struct SeatRequestRejection: Error, Equatable, Sendable {
  public let code: MultiplayerReasonCode
  /// For logs only.
  public let detail: String

  public init(_ code: MultiplayerReasonCode, detail: String) {
    self.code = code
    self.detail = detail
  }
}

public enum SessionSnapshot: Hashable, Sendable {
  /// The same for everyone.
  case scoreSheet(Game)
  /// The cards as one player sees them.
  case table(TableSnapshot)

  public var game: Game {
    switch self {
    case .scoreSheet(let game):
      return game
    case .table(let table):
      return table.view.game
    }
  }
}
