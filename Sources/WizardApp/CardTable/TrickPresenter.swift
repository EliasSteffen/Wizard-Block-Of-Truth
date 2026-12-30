import Foundation
import Observation
import WizardCardPlay

/// Keeps a finished trick on the table for a moment. The engine is already waiting for the next card by then.
@MainActor
@Observable
final class TrickPresenter {
  /// Shown in place of the running trick; nobody plays on this phone until it is gone.
  private(set) var finishedTrick: CompletedTrick?

  /// A round index and the trick, because two rounds could have the same trick.
  private struct Seen: Equatable {
    let roundIndex: Int
    let trick: Trick
  }

  @ObservationIgnored private var lastSeen: Seen?
  @ObservationIgnored private var hasStarted = false
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private let pause: @MainActor () async -> Void

  init(pause: @escaping @MainActor () async -> Void = { try? await Task.sleep(for: .milliseconds(1700)) }) {
    self.pause = pause
  }

  /// Call with every new view of the table. A trick that was over before the screen opened is not shown again.
  func update(_ view: SeatView) {
    let seen = view.lastTrick.map { Seen(roundIndex: view.roundIndex, trick: $0.trick) }
    defer {
      lastSeen = seen
      hasStarted = true
    }
    guard hasStarted, seen != lastSeen, let trick = view.lastTrick else { return }
    finishedTrick = trick
    task?.cancel()
    task = Task { [weak self, pause] in
      await pause()
      guard !Task.isCancelled else { return }
      self?.finishedTrick = nil
    }
  }
}
