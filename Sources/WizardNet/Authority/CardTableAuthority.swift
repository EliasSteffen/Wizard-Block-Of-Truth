import Foundation
import WizardCardPlay
import WizardDomain

/// A game with cards on the phones. Holds the only complete picture of the table; every seat, the host's own
/// included, gets its `SeatView`.
@MainActor
public final class CardTableAuthority: SessionAuthority {
  public private(set) var table: CardTable
  /// The computer plays for these players until their phone is back.
  public private(set) var standIns: Set<UUID> = []
  private var connectedSeats: Set<UUID> = []
  private let shuffler: any DeckShuffling

  public init(table: CardTable, shuffler: any DeckShuffling = SystemShuffler()) {
    self.table = table
    self.shuffler = shuffler
  }

  public var game: Game { table.game }
  public var requiredCapability: SessionCapability? { .cardPlay }
  public var needsEverySeatTaken: Bool { true }

  /// Seats that belong to the computer for the whole game.
  public var computerSeats: Set<UUID> { Set(game.players.filter(\.isComputer).map(\.id)) }

  /// Everyone the computer plays for right now.
  public var seatsPlayedByComputer: Set<UUID> { computerSeats.union(standIns) }

  public func start(dealer: UUID, rules: GameRules) throws {
    try table.start(dealer: dealer, rules: rules)
  }

  public func setPlayers(_ players: [Player]) {
    table.setPlayers(players)
  }

  /// The table alone writes on the score sheet.
  public func apply(_ commands: [GameCommand], validate: ((Game) throws -> Void)?) throws {
    throw HostSessionError.unauthorizedCommand
  }

  public func handle(_ request: SeatRequest, from seat: UUID) throws(SeatRequestRejection) {
    guard case .action(let action, let moment) = request else {
      throw SeatRequestRejection(.notAuthorized, detail: "The card table keeps the score itself.")
    }
    guard table.game.hasStarted else {
      throw SeatRequestRejection(.gameNotStarted, detail: "Not started.")
    }
    do {
      try table.apply(action, by: seat, at: moment, shuffler: shuffler)
    } catch {
      let code = (error as? CardPlayError).map(MultiplayerReasonCode.init) ?? .internalError
      throw SeatRequestRejection(code, detail: String(describing: error))
    }
  }

  public func snapshot(for seat: UUID) -> SessionSnapshot {
    .table(tableSnapshot(for: seat))
  }

  public func tableSnapshot(for seat: UUID) -> TableSnapshot {
    TableSnapshot(view: table.view(for: seat), presence: presence)
  }

  public func connectedSeatsDidChange(_ seats: Set<UUID>) -> Bool {
    guard seats != connectedSeats else { return false }
    connectedSeats = seats
    standIns.subtract(seats)
    return table.game.hasStarted
  }

  // MARK: - Computer players

  /// One person against the computer: the game runs and nobody can join it any more.
  public var isSolo: Bool {
    game.hasStarted && game.players.count { !$0.isComputer } == 1
  }

  /// During the game: the computer plays for someone whose phone is gone.
  func setStandIn(_ seat: UUID, _ isPlaying: Bool) {
    if isPlaying, !connectedSeats.contains(seat), !computerSeats.contains(seat) {
      standIns.insert(seat)
    } else {
      standIns.remove(seat)
    }
  }

  private var presence: [UUID: SeatPresence] {
    var presence: [UUID: SeatPresence] = [:]
    for player in table.game.players {
      if seatsPlayedByComputer.contains(player.id) {
        presence[player.id] = .computer
      } else {
        presence[player.id] = connectedSeats.contains(player.id) ? .present : .away
      }
    }
    return presence
  }
}

/// Who plays a seat right now.
public enum SeatPresence: String, Codable, Sendable {
  case present
  /// The phone lost its connection or the player left.
  case away
  case computer
}

/// What a player gets of a card table.
public struct TableSnapshot: Hashable, Codable, Sendable {
  public let view: SeatView
  public let presence: [UUID: SeatPresence]

  public init(view: SeatView, presence: [UUID: SeatPresence]) {
    self.view = view
    self.presence = presence
  }
}

extension MultiplayerReasonCode {
  init(_ error: CardPlayError) {
    switch error {
    case .unknownSeat:
      self = .seatNotFound
    case .notYourTurn:
      self = .notYourTurn
    case .cardNotInHand:
      self = .cardNotInHand
    case .mustFollowSuit:
      self = .mustFollowSuit
    case .notAllowed:
      self = .invalidValue
    case .outdated:
      self = .outdatedAction
    }
  }
}
