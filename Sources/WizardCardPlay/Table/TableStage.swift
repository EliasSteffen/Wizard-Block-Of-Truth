import Foundation

/// What the table is waiting for.
public enum TableStage: Hashable, Codable, Sendable {
  case notStarted
  case readyToDeal(dealer: UUID)
  case choosingTrump(UUID)
  /// Open bidding: the one player whose turn it is. Secret bidding: everyone without a bet.
  case bidding(waitingFor: [UUID])
  case playing(UUID)
  case declaring(UUID)
  case changingBet(UUID)
  case passing(waitingFor: [UUID])
  case exchanging(UUID)
  case finished

  public var waitingFor: [UUID] {
    switch self {
    case .readyToDeal(let seat), .choosingTrump(let seat), .playing(let seat), .declaring(let seat),
      .changingBet(let seat), .exchanging(let seat):
      return [seat]
    case .bidding(let seats), .passing(let seats):
      return seats
    case .notStarted, .finished:
      return []
    }
  }
}

/// Which decision an action was meant for, so a late one can't hit the next trick.
public struct TableMoment: Hashable, Codable, Sendable {
  public let round: Int
  public let trick: Int

  public init(round: Int, trick: Int) {
    self.round = round
    self.trick = trick
  }
}
