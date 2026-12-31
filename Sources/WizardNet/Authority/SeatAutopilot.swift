import Foundation
import WizardCardPlay

/// Plays the seats the computer has at a card table, slowly enough that people can follow. Moves go through the
/// session like everyone else's.
@MainActor
public final class SeatAutopilot {
  /// What the screens still show when it is the computer's turn.
  public enum Opening {
    /// The cards are shuffled and dealt.
    case round
    /// The last trick goes to its winner.
    case trick
  }

  public typealias Pace = @MainActor (TableStage, Opening?) -> Duration

  private let session: HostSessionService
  private let authority: CardTableAuthority
  private let agent: any SeatAgent
  private let pace: Pace
  private var task: Task<Void, Never>?

  public init(
    session: HostSessionService,
    authority: CardTableAuthority,
    agent: any SeatAgent = HeuristicAgent(),
    pace: @escaping Pace = SeatAutopilot.comfortablePace
  ) {
    self.session = session
    self.authority = authority
    self.agent = agent
    self.pace = pace
  }

  /// Everyone should see who is thinking before the card comes. The screens need longer to deal a round and to show who
  /// gets a trick.
  public static let comfortablePace: Pace = { stage, opening in
    switch opening {
    case .round:
      return .milliseconds(4800)
    case .trick:
      return .milliseconds(3800)
    case nil:
      if case .bidding = stage { return .milliseconds(1100) }
      return .milliseconds(1400)
    }
  }

  /// Call after every change. Plays on when the table waits for the computer.
  public func tableDidChange() {
    guard task == nil, nextSeat != nil else { return }
    let pause = pace(authority.table.stage, opening)
    task = Task { [weak self] in
      try? await Task.sleep(for: pause)
      guard !Task.isCancelled, let self else { return }
      self.task = nil
      self.playOneSeat()
      self.tableDidChange()
    }
  }

  private var opening: Opening? {
    let table = authority.table
    switch table.stage {
    case .choosingTrump:
      return .round
    case .bidding(let waiting):
      let isFirst = waiting.count == table.game.players.count
      return isFirst && table.deal?.turnedUp?.letsPlayerChooseTrump != true ? .round : nil
    default:
      return table.moment.trick > 0 && table.isBetweenTricks ? .trick : nil
    }
  }

  public func stop() {
    task?.cancel()
    task = nil
  }

  /// Dealing is left to the people: they decide when they have looked at the result long enough.
  private var nextSeat: UUID? {
    if case .readyToDeal = authority.table.stage { return nil }
    return session.isActive ? authority.table.stage.waitingFor.first(where: authority.seatsPlayedByComputer.contains) : nil
  }

  private func playOneSeat() {
    guard let seat = nextSeat else { return }
    let view = authority.table.view(for: seat)
    guard let action = agent.action(for: view) else { return }
    session.submit(.action(action, at: view.moment), from: seat)
  }
}
