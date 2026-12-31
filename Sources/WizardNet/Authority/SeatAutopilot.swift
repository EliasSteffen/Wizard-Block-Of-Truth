import Foundation
import WizardCardPlay

/// Keeps a card table going: deals every round and plays the seats the computer has. Waits until every phone has shown
/// the last move, so nobody misses anything and a player who skips an animation doesn't wait for a clock. Moves go
/// through the session like everyone else's.
@MainActor
public final class SeatAutopilot {
  public struct Pace {
    /// From the moment everyone has seen the last move until the next one.
    public let pause: @MainActor (SeatView) -> Duration
    /// For phones that don't say what they show, e.g. because the app is in the background. Longer than anything the
    /// screens show at once.
    public let patience: Duration

    public init(patience: Duration, pause: @escaping @MainActor (SeatView) -> Duration) {
      self.patience = patience
      self.pause = pause
    }

    /// Everyone should see who is thinking before the card comes, who begins, and what the Witch or the Cloud did.
    @MainActor public static let comfortable = Pace(patience: .seconds(12)) { view in
      if case .choosingTrump = view.stage { return .milliseconds(1800) }
      guard let beginner = view.beginner, view.stage.waitingFor.contains(beginner) else { return .milliseconds(700) }
      let hasNews = view.lastTrick?.exchange != nil || view.betChange != nil
      return .milliseconds(hasNews ? 2800 : 1200)
    }
  }

  /// What the computer waits for.
  private struct Wait: Equatable {
    let revision: Int
    let isShownToEveryone: Bool
  }

  private let session: HostSessionService
  private let authority: CardTableAuthority
  private let agent: any SeatAgent
  private let pace: Pace
  private var current: Wait?
  private var task: Task<Void, Never>?

  public init(
    session: HostSessionService,
    authority: CardTableAuthority,
    agent: any SeatAgent = HeuristicAgent(),
    pace: Pace = .comfortable
  ) {
    self.session = session
    self.authority = authority
    self.agent = agent
    self.pace = pace
  }

  /// Call after every change and whenever a phone has caught up. Goes on when the table waits for the computer.
  public func tableDidChange() {
    guard let seat = nextSeat else { return stop() }
    let wait = Wait(revision: session.revision, isShownToEveryone: session.isTableShownToEveryone)
    guard wait != current else { return }
    task?.cancel()
    current = wait
    let pause = wait.isShownToEveryone ? pace.pause(authority.table.view(for: seat)) : pace.patience
    task = Task { [weak self] in
      try? await Task.sleep(for: pause)
      guard !Task.isCancelled, let self else { return }
      self.task = nil
      self.current = nil
      self.playOneSeat()
      self.tableDidChange()
    }
  }

  public func stop() {
    task?.cancel()
    task = nil
    current = nil
  }

  /// Dealing is nobody's decision, so it happens by itself for every dealer.
  private var nextSeat: UUID? {
    guard session.isActive else { return nil }
    if case .readyToDeal(let dealer) = authority.table.stage { return dealer }
    return authority.table.stage.waitingFor.first(where: authority.seatsPlayedByComputer.contains)
  }

  private func playOneSeat() {
    guard let seat = nextSeat else { return }
    let view = authority.table.view(for: seat)
    guard let action = agent.action(for: view) else { return }
    session.submit(.action(action, at: view.moment), from: seat)
  }
}
