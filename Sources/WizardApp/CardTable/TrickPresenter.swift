import Foundation
import Observation
import WizardCardPlay

/// Shows the round one step at a time: the deck is shuffled and dealt, every card of a trick gets its moment, then
/// everyone sees who gets the trick, then the cards are pushed together and go there. The engine is usually further by
/// then. Who doesn't want to watch can `skip()`.
@MainActor
@Observable
final class TrickPresenter {
  /// What lies on the table on this screen.
  struct Scene: Equatable {
    /// Only with the cards that are already on show.
    let trick: Trick
    /// Set once all cards are on show and the winner is marked.
    var result: CompletedTrick?
    /// The cards are pushed together to go to the winner.
    var isGathered = false
  }

  /// The cards of a new round on their way to the players.
  struct Dealing: Equatable {
    /// Beginning with the first to get cards.
    let seats: [UUID]
    let handSize: Int
    /// Handed out so far, one after the other around the table; `nil` while the deck is shuffled.
    var packets: Int?

    /// Large hands are dealt in at most five packets.
    private var packetSize: Int { max(1, (handSize + 4) / 5) }
    var packetCount: Int { seats.count * ((handSize + packetSize - 1) / packetSize) }

    func cards(of seat: UUID) -> Int {
      guard let packets, let index = seats.firstIndex(of: seat) else { return 0 }
      return min(handSize, (packets + seats.count - 1 - index) / seats.count * packetSize)
    }
  }

  /// A step that takes its time.
  enum Beat: Equatable {
    case shuffling
    /// One of so many packets.
    case packet(of: Int)
    case card
    case result
    case gathering
    case collecting

    /// Beats that are skipped together.
    enum Phase {
      case dealing, playing, collecting
    }

    var phase: Phase {
      switch self {
      case .shuffling, .packet:
        return .dealing
      case .card:
        return .playing
      case .result, .gathering, .collecting:
        return .collecting
      }
    }

    var duration: Duration {
      switch self {
      case .shuffling:
        return .milliseconds(1400)
      case .packet(let count):
        return .milliseconds(min(160, 1800 / max(1, count)))
      case .card:
        return .milliseconds(650)
      case .result:
        return .milliseconds(1100)
      case .gathering:
        return .milliseconds(500)
      case .collecting:
        return .milliseconds(450)
      }
    }
  }

  /// `nil` while nobody is playing cards.
  private(set) var scene: Scene?
  private var dealing: Dealing?
  /// The round whose cards everyone has.
  private var dealtRound: Int?
  /// What is being shown right now.
  private var current: Beat?

  /// A round index and the trick, because two rounds could have the same trick.
  private struct Seen: Equatable {
    let roundIndex: Int
    let trick: Trick
  }

  private struct Step {
    let scene: Scene?
    var dealing: Dealing?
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
      dealtRound = view.stage.isDealt ? view.roundIndex : nil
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
    current != nil || (latest != nil && nextStep(to: view)?.beat != nil)
  }

  /// Ends what is being shown right now: the deal, cards being played or the trick on its way to the winner.
  func skip() {
    guard let current else { return }
    task?.cancel()
    task = nil
    playBack(skipping: current.phase)
  }

  /// Where the cards of the round are; `nil` once everyone has theirs.
  func dealing(in view: SeatView) -> Dealing? {
    guard latest != nil, view.stage.isDealt, view.roundIndex != dealtRound else { return nil }
    return dealing ?? Dealing(seats: view.seatsAfterDealer, handSize: view.round?.handSize ?? 0)
  }

  /// Cards a player holds as far as this screen has told.
  func heldCards(of seat: UUID, in view: SeatView) -> Int {
    if let dealing = dealing(in: view) { return dealing.cards(of: seat) }
    let tricks = [seen(in: view) == lastSeen ? nil : view.lastTrick?.trick, view.trick]
    let unseen = latest == nil ? 0 : tricks.compactMap { $0 }.reduce(0) { count, trick in
      count + trick.plays.dropFirst(cardsOnShow(of: trick)).count { $0.seat == seat }
    }
    return (view.seats[seat]?.cardCount ?? 0) + unseen
  }

  /// Tricks that lie in front of a player on this screen.
  func wonTricks(of seat: UUID, in view: SeatView) -> Int {
    let won = view.seats[seat]?.wonTricks ?? 0
    let isOnTheTable = latest != nil && (seen(in: view) != lastSeen || scene?.result != nil)
    return isOnTheTable && view.lastTrick?.winner == seat ? won - 1 : won
  }

  private func playBack(skipping skipped: Beat.Phase? = nil) {
    while let latest, let step = nextStep(to: latest) {
      scene = step.scene
      if dealing != nil, step.dealing == nil { dealtRound = latest.roundIndex }
      dealing = step.dealing
      if let result = step.scene?.result {
        lastSeen = Seen(roundIndex: latest.roundIndex, trick: result.trick)
      }
      guard let beat = step.beat, beat.phase != skipped else { continue }
      current = beat
      task = Task { [weak self, pause] in
        await pause(beat)
        guard !Task.isCancelled else { return }
        self?.task = nil
        self?.playBack()
      }
      return
    }
    current = nil
  }

  private func nextStep(to view: SeatView) -> Step? {
    if var next = dealing(in: view) {
      guard dealing != nil else { return Step(scene: nil, dealing: next, beat: .shuffling) }
      let packets = next.packets ?? 0
      guard packets < next.packetCount else { return Step(scene: nil, beat: nil) }
      next.packets = packets + 1
      return Step(scene: nil, dealing: next, beat: .packet(of: next.packetCount))
    }
    if let last = view.lastTrick, seen(in: view) != lastSeen {
      let count = cardsOnShow(of: last.trick)
      return count < last.trick.plays.count
        ? Step(scene: Scene(trick: last.trick.prefix(count + 1)), beat: .card)
        : Step(scene: Scene(trick: last.trick, result: last), beat: .result)
    }
    if var scene, let result = scene.result {
      guard !view.stage.isAfterTrick else { return nil }
      guard scene.isGathered else {
        scene.isGathered = true
        return Step(scene: scene, beat: .gathering)
      }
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

extension SeatView {
  /// In the order they get cards, bet and play.
  fileprivate var seatsAfterDealer: [UUID] {
    let seats = game.players.map(\.id)
    guard let dealer = round.flatMap({ seats.firstIndex(of: $0.dealer) }) else { return seats }
    return Array(seats[(dealer + 1)...] + seats[...dealer])
  }
}

extension TableStage {
  /// The players have the cards of the round.
  var isDealt: Bool {
    switch self {
    case .choosingTrump, .bidding, .playing, .declaring, .changingBet, .passing, .exchanging:
      return true
    case .notStarted, .readyToDeal, .finished:
      return false
    }
  }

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
