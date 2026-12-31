import Foundation
import WizardCardPlay

/// Plays the seats the computer has at a card table, slowly enough that people can follow. Moves go through the
/// session like everyone else's.
@MainActor
public final class SeatAutopilot {
  public typealias Pace = @MainActor (TableStage, _ isNewTrick: Bool) -> Duration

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

  /// Everyone should see who is thinking before the card comes. After a trick the screens first show who gets it, so the
  /// next one starts later.
  public static let comfortablePace: Pace = { stage, isNewTrick in
    if isNewTrick { return .milliseconds(3800) }
    if case .bidding = stage { return .milliseconds(1100) }
    return .milliseconds(1400)
  }

  /// Call after every change. Plays on when the table waits for the computer.
  public func tableDidChange() {
    guard task == nil, nextSeat != nil else { return }
    let isNewTrick = authority.table.moment.trick > 0 && authority.table.isBetweenTricks
    let pause = pace(authority.table.stage, isNewTrick)
    task = Task { [weak self] in
      try? await Task.sleep(for: pause)
      guard !Task.isCancelled, let self else { return }
      self.task = nil
      self.playOneSeat()
      self.tableDidChange()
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
