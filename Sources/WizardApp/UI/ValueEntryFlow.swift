import Foundation
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Entering the bets or won tricks of the open round one player after another, before anything is saved.
///
/// `base` is the stored game, `edits` what was typed here. Rows of other players (a guest's phone, or simply not part
/// of this entry) always show the stored value, also when it changes meanwhile (`refresh(from:)`).
struct ValueEntryFlow: Equatable {
  enum Kind: Hashable, Sendable {
    case bets
    case wonTricks
  }

  let kind: Kind
  let roundIndex: Int
  /// The players entered here, in this order.
  let playerIDs: [UUID]
  /// Won tricks can only be saved when they add up. The multi-phone host saves them earlier, because guests may still
  /// be missing; the sum is then checked when the round is finalized.
  let requiresTrickSum: Bool
  private(set) var base: Game
  private(set) var edits: [UUID: Int] = [:]
  private(set) var selectedPlayerID: UUID?
  private var history: [UUID] = []
  private var bombEdit: Bool?

  init?(kind: Kind, game: Game, playerIDs: [UUID], requiresTrickSum: Bool = true) {
    guard let round = game.currentRound, !round.isFinalized, !playerIDs.isEmpty else { return nil }
    self.kind = kind
    self.roundIndex = game.currentRoundIndex
    self.playerIDs = playerIDs
    self.requiresTrickSum = requiresTrickSum
    self.base = game
    self.selectedPlayerID = playerIDs.first { value(for: $0) == nil } ?? playerIDs.first
  }

  // MARK: - Reading

  /// The game as it would be after saving.
  var draft: Game {
    var game = base
    for (playerId, value) in edits {
      switch kind {
      case .bets:
        game.rounds[roundIndex].entries[playerId]?.bet = value
      case .wonTricks:
        game.rounds[roundIndex].entries[playerId]?.got = value
      }
    }
    if let bombEdit {
      game.rounds[roundIndex].bombPlayed = bombEdit
    }
    return game
  }

  var round: Round { draft.rounds[roundIndex] }
  var handSize: Int { base.rounds[roundIndex].handSize }
  var hasChanges: Bool { !commands.isEmpty }

  func value(for playerId: UUID) -> Int? {
    if let edit = edits[playerId] { return edit }
    let entry = base.rounds[roundIndex].entries[playerId]
    switch kind {
    case .bets:
      return entry?.bet
    case .wonTricks:
      return entry?.got
    }
  }

  /// All entered values of the round, other players included.
  var total: Int {
    base.players.reduce(0) { $0 + (value(for: $1.id) ?? 0) }
  }

  /// What the values are compared to: the tricks of the round.
  var target: Int {
    kind == .wonTricks && bombPlayed ? max(0, handSize - 1) : handSize
  }

  /// Every player entered here has a value.
  var isComplete: Bool {
    playerIDs.allSatisfy { value(for: $0) != nil }
  }

  /// The bet the selected player may not place (only once all others are in).
  var forbiddenValue: Int? {
    guard kind == .bets, let selectedPlayerID else { return nil }
    return draft.forbiddenBet(for: selectedPlayerID, inRoundAt: roundIndex)
  }

  /// The won tricks that are left for the selected player when everyone else has theirs.
  var remainingTricks: Int? {
    guard kind == .wonTricks, let selectedPlayerID else { return nil }
    let others = base.players.filter { $0.id != selectedPlayerID }
    guard others.allSatisfy({ value(for: $0.id) != nil }) else { return nil }
    let left = target - others.reduce(0) { $0 + (value(for: $1.id) ?? 0) }
    return (0...handSize).contains(left) ? left : nil
  }

  /// The rule the complete round breaks right now, if any.
  var violation: Constraint? {
    let draft = draft
    let round = draft.rounds[roundIndex]
    switch kind {
    case .bets:
      return draft.gameConstraints(forRoundAt: roundIndex)
        .first { !$0.isSatisfied(round: round, players: draft.players) }
        .map { .game($0) }
    case .wonTricks:
      guard requiresTrickSum, round.areAllTricksEntered, total != target else { return nil }
      return .round(bombPlayed ? .gotSumEqualsHandSizeMinusOne : .gotSumEqualsHandSize)
    }
  }

  var canSave: Bool { isComplete && violation == nil }

  /// The Bomb was played in this round (only offered while entering won tricks).
  var bombPlayed: Bool {
    get { bombEdit ?? base.rounds[roundIndex].bombPlayed }
    set { bombEdit = newValue }
  }

  /// Saving also ends the round: every won trick of the table is in and they add up. Nobody has to confirm that again.
  var finishesRound: Bool {
    kind == .wonTricks && round.areAllBetsPlaced && round.areAllTricksEntered && total == target
  }

  /// What saving does, ready for `GameStoring.applyBatch`: the changes, and the end of the round when they complete it.
  var commandsToSave: [GameCommand] {
    guard finishesRound else { return commands }
    let constraints = MultiPhoneHostRules.finalizeConstraints(
      for: round,
      bombAvailable: base.specialCards.contains(.bomb)
    )
    return commands + [.finalizeCurrentRound(roundConstraints: constraints)]
  }

  /// Every value that changed.
  var commands: [GameCommand] {
    var commands: [GameCommand] = []
    if let bombEdit, bombEdit != base.rounds[roundIndex].bombPlayed {
      commands.append(.setBombPlayed(roundIndex: roundIndex, played: bombEdit))
    }
    for playerId in playerIDs {
      guard let value = edits[playerId], value != storedValue(for: playerId) else { continue }
      switch kind {
      case .bets:
        commands.append(.submitBet(playerId: playerId, roundIndex: roundIndex, bet: value))
      case .wonTricks:
        commands.append(.submitGot(playerId: playerId, roundIndex: roundIndex, got: value))
      }
    }
    return commands
  }

  // MARK: - Entering

  mutating func select(_ playerId: UUID) {
    guard playerIDs.contains(playerId) else { return }
    selectedPlayerID = playerId
  }

  /// Sets the selected player's value and moves on to the next player without one.
  mutating func enter(_ value: Int) {
    guard let selectedPlayerID, (0...handSize).contains(value), value != forbiddenValue else { return }
    edits[selectedPlayerID] = value
    history.removeAll { $0 == selectedPlayerID }
    history.append(selectedPlayerID)
    let index = playerIDs.firstIndex(of: selectedPlayerID) ?? 0
    let following = playerIDs[(index + 1)...] + playerIDs[..<index]
    if let next = following.first(where: { self.value(for: $0) == nil }) {
      self.selectedPlayerID = next
    }
  }

  var canUndo: Bool { !history.isEmpty }

  /// Takes back the last typed value and selects its player again.
  mutating func undo() {
    guard let last = history.popLast() else { return }
    edits[last] = nil
    selectedPlayerID = last
  }

  /// The stored game changed (a guest sent a value). Returns `false` when this round can no longer be edited.
  mutating func refresh(from game: Game) -> Bool {
    guard game.id == base.id, game.currentRoundIndex == roundIndex, let round = game.currentRound, !round.isFinalized
    else { return false }
    base = game
    return true
  }

  private func storedValue(for playerId: UUID) -> Int? {
    let entry = base.rounds[roundIndex].entries[playerId]
    return kind == .bets ? entry?.bet : entry?.got
  }
}

extension Round {
  /// The scoreboard has room for won tricks once someone has some. The multi-phone host (`isEditable`) sees the empty
  /// fields as soon as all bets are in, to enter the tricks of a guest.
  func showsWonTricks(isEditable: Bool) -> Bool {
    areAllBetsPlaced && (isEditable || entries.values.contains { $0.got != nil })
  }
}
