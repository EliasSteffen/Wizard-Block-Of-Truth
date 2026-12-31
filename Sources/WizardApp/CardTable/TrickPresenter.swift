import Foundation
import Observation
import WizardCardPlay

/// Shows the tricks one step at a time: every card gets its moment, then everyone sees who gets the trick, then the
/// cards go there. The engine is usually further by then.
@MainActor
@Observable
final class TrickPresenter {
  /// What lies on the table on this screen.
  struct Scene: Equatable {
    /// Only with the cards that are already on show.
    let trick: Trick
    /// Set once all cards are on show and the winner is marked.
    var result: CompletedTrick?
  }

  /// A step that takes its time.
  enum Beat {
    case card
    case result
    case collecting

    var duration: Duration {
      switch self {
      case .card:
        return .milliseconds(650)
      case .result:
        return .milliseconds(1700)
      case .collecting:
        return .milliseconds(450)
      }
    }
  }

  /// `nil` while nobody is playing cards.
  private(set) var scene: Scene?
  private var isPlayingBack = false

  /// A round index and the trick, because two rounds could have the same trick.
  private struct Seen: Equatable {
    let roundIndex: Int
    let trick: Trick
  }

  private struct Step {
    let scene: Scene?
    /// `nil`: nothing to look at, go on right away.
    let beat: Beat?
  }

  @ObservationIgnored private var latest: SeatView?
  /// The last trick whose winner has been shown.
  @ObservationIgnored private var lastSeen: Seen?
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private let pause: @MainActor (Beat) async -> Void

  init(pause: @escaping @MainActor (Beat) async -> Void = { try? await Task.sleep(for: $0.duration) }) {
    self.pause = pause
  }

  /// Call with every new view of the table. What happened before the screen opened is not shown again.
  func update(_ view: SeatView) {
    let isFirst = latest == nil
    latest = view
    if isFirst {
      lastSeen = seen(in: view)
      if view.stage.isAfterTrick, let last = view.lastTrick {
        scene = Scene(trick: last.trick, result: last)
      } else {
        scene = view.trick.map { Scene(trick: $0) }
      }
    } else if task == nil {
      playBack()
    }
  }

  /// The screen still has something to show before it is up to date with `view`. Nobody plays on this phone until then.
  func isBehind(_ view: SeatView) -> Bool {
    isPlayingBack || (latest != nil && nextStep(to: view)?.beat != nil)
  }

  /// Tricks won as far as this screen has told.
  func wonTricks(of seat: UUID, in view: SeatView) -> Int {
    let won = view.seats[seat]?.wonTricks ?? 0
    let isStillOpen = latest != nil && seen(in: view) != lastSeen && view.lastTrick?.winner == seat
    return isStillOpen ? won - 1 : won
  }

  private func playBack() {
    while let latest, let step = nextStep(to: latest) {
      scene = step.scene
      if let result = step.scene?.result {
        lastSeen = Seen(roundIndex: latest.roundIndex, trick: result.trick)
      }
      guard let beat = step.beat else { continue }
      isPlayingBack = true
      task = Task { [weak self, pause] in
        await pause(beat)
        self?.task = nil
        self?.playBack()
      }
      return
    }
    isPlayingBack = false
  }

  private func nextStep(to view: SeatView) -> Step? {
    if let last = view.lastTrick, seen(in: view) != lastSeen {
      let count = cardsOnShow(of: last.trick)
      return count < last.trick.plays.count
        ? Step(scene: Scene(trick: last.trick.prefix(count + 1)), beat: .card)
        : Step(scene: Scene(trick: last.trick, result: last), beat: .result)
    }
    if let result = scene?.result {
      guard !view.stage.isAfterTrick else { return nil }
      return Step(scene: Scene(trick: (view.trick ?? result.trick).prefix(0)), beat: .collecting)
    }
    if let trick = view.trick {
      let count = cardsOnShow(of: trick)
      if count < trick.plays.count {
        return Step(scene: Scene(trick: trick.prefix(count + 1)), beat: .card)
      }
    }
    // The first trick begins, a card was declared, or the round is over.
    let next = view.trick.map { Scene(trick: $0) }
    return next == scene ? nil : Step(scene: next, beat: nil)
  }

  /// How many cards of `trick` are on show. Compares cards only, a declaration may follow later.
  private func cardsOnShow(of trick: Trick) -> Int {
    guard let scene, scene.result == nil, scene.trick.leader == trick.leader else { return 0 }
    let shown = scene.trick.plays
    return trick.plays.map(\.card).starts(with: shown.map(\.card)) ? shown.count : 0
  }

  private func seen(in view: SeatView) -> Seen? {
    view.lastTrick.map { Seen(roundIndex: view.roundIndex, trick: $0.trick) }
  }
}

extension TableStage {
  /// The trick is over, but not everything it does: Cloud, Juggler or Witch.
  var isAfterTrick: Bool {
    switch self {
    case .changingBet, .passing, .exchanging:
      return true
    case .notStarted, .readyToDeal, .choosingTrump, .bidding, .playing, .declaring, .finished:
      return false
    }
  }

  var isBidding: Bool {
    if case .bidding = self { return true }
    return false
  }

  var isBeforeFirstTrick: Bool {
    switch self {
    case .choosingTrump, .bidding:
      return true
    case .notStarted, .readyToDeal, .playing, .declaring, .changingBet, .passing, .exchanging, .finished:
      return false
    }
  }
}
