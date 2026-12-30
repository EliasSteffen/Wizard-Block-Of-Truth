import Foundation

public enum GameCommand: Hashable, Codable, Sendable {
  case startNewGame(startingDealer: UUID)
  case submitBet(playerId: UUID, roundIndex: Int, bet: Int)
  case submitGot(playerId: UUID, roundIndex: Int, got: Int)
  case finalizeCurrentRound(roundConstraints: [Constraint.RoundConstraint]? = nil)
  case markCloudCardResolved(roundIndex: Int)
  /// Declares (or clears) the Bomb for a round that is still open (host / single-phone only). Persisted on the round
  /// (`Round.bombPlayed`) so guests see it; `finalizeCurrentRound` without explicit constraints then expects the won
  /// tricks to add up to `handSize - 1`. Declaring requires the Bomb in `Game.specialCards`; clearing is always allowed.
  case setBombPlayed(roundIndex: Int, played: Bool)
  /// Corrects an already finalized round (host / single-phone only): replaces every player's bet and won tricks and
  /// records whether the Bomb / Cloud card were played. Validated atomically; see `applyEditFinalizedRound`.
  case editFinalizedRound(roundIndex: Int, entries: [UUID: RoundEntry], bombPlayed: Bool, cloudCardPlayed: Bool)
  /// Changes who deals the open round and in which order everyone sits (host / single-phone only). `playerOrder` names
  /// every player once. Later rounds follow the new order; finished rounds keep their dealer and all values stay.
  case arrangeTable(playerOrder: [UUID], dealer: UUID)
  /// Notes the trump of any round, or removes it with `nil` (host / single-phone only).
  case setTrump(roundIndex: Int, trump: Trump?)
  /// Clears everything entered in the round that is still open (host only): its cards are dealt again.
  case restartRound(roundIndex: Int)
}

extension GameCommand {
  func apply(to game: inout Game) throws {
    switch self {
    case .startNewGame(let startingDealer):
      guard game.rounds.isEmpty else { throw DomainError.gameAlreadyStarted }
      guard game.players.contains(where: { $0.id == startingDealer }) else {
        throw DomainError.unknownPlayerId(startingDealer)
      }
      guard let firstHandSize = game.plannedHandSizes.first else {
        throw DomainError.invalidPlayerCount(game.players.count)
      }
      let entries = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, RoundEntry()) })
      let round = Round(
        handSize: firstHandSize,
        dealer: startingDealer,
        entries: entries,
        isFinalized: false,
        cloudCardResolved: false
      )
      game.rounds = [round]
      game.currentRoundIndex = 0

    case .submitBet(let playerId, let roundIndex, let bet):
      try mutateEntry(game: &game, playerId: playerId, roundIndex: roundIndex) { entry in
        entry.bet = bet
      }
      try validateImmediateInputs(game: game, roundIndex: roundIndex)

    case .submitGot(let playerId, let roundIndex, let got):
      try mutateEntry(game: &game, playerId: playerId, roundIndex: roundIndex) { entry in
        entry.got = got
      }
      try validateImmediateInputs(game: game, roundIndex: roundIndex)

    case .markCloudCardResolved(let roundIndex):
      guard (0..<game.rounds.count).contains(roundIndex) else {
        throw DomainError.invalidRoundIndex(roundIndex)
      }
      if game.rounds[roundIndex].isFinalized {
        throw DomainError.roundAlreadyFinalized
      }
      game.rounds[roundIndex].cloudCardResolved = true

    case .setBombPlayed(let roundIndex, let played):
      guard (0..<game.rounds.count).contains(roundIndex) else {
        throw DomainError.invalidRoundIndex(roundIndex)
      }
      if game.rounds[roundIndex].isFinalized {
        throw DomainError.roundAlreadyFinalized
      }
      if played && !game.specialCards.contains(.bomb) {
        throw DomainError.specialCardsNotEnabled
      }
      game.rounds[roundIndex].bombPlayed = played

    case .editFinalizedRound(let roundIndex, let entries, let bombPlayed, let cloudCardPlayed):
      try applyEditFinalizedRound(
        game: &game,
        roundIndex: roundIndex,
        entries: entries,
        bombPlayed: bombPlayed,
        cloudCardPlayed: cloudCardPlayed
      )

    case .setTrump(let roundIndex, let trump):
      guard game.rounds.indices.contains(roundIndex) else {
        throw DomainError.invalidRoundIndex(roundIndex)
      }
      game.rounds[roundIndex].trump = trump

    case .restartRound(let roundIndex):
      guard game.rounds.indices.contains(roundIndex) else {
        throw DomainError.invalidRoundIndex(roundIndex)
      }
      let round = game.rounds[roundIndex]
      guard !round.isFinalized else {
        throw DomainError.roundAlreadyFinalized
      }
      game.rounds[roundIndex] = Round(
        handSize: round.handSize,
        dealer: round.dealer,
        entries: round.entries.mapValues { _ in RoundEntry() }
      )

    case .arrangeTable(let playerOrder, let dealer):
      try applyArrangeTable(game: &game, playerOrder: playerOrder, dealer: dealer)

    case .finalizeCurrentRound(let roundConstraints):
      guard !game.rounds.isEmpty else {
        throw DomainError.invalidRoundIndex(game.currentRoundIndex)
      }
      let roundIndex = game.currentRoundIndex
      if !(0..<game.rounds.count).contains(roundIndex) {
        throw DomainError.invalidRoundIndex(roundIndex)
      }
      if game.rounds[roundIndex].isFinalized {
        throw DomainError.roundAlreadyFinalized
      }
      // Validate constraints before finalizing. Game constraints (e.g. bet sum ≠ hand size)
      // apply only during bidding; after cloud adjustment the bet sum may equal hand size.
      // Without explicit constraints the round's declared Bomb (`setBombPlayed`) picks the won-tricks sum rule.
      let roundConstraintsToUse = roundConstraints
        ?? [game.rounds[roundIndex].bombPlayed ? .gotSumEqualsHandSizeMinusOne : .gotSumEqualsHandSize]
      try game.rounds[roundIndex].validateConstraints(
        players: game.players,
        gameConstraints: [],
        roundConstraints: roundConstraintsToUse
      )
      // Ensure all inputs present.
      let entries = game.rounds[roundIndex].entries
      guard entries.values.allSatisfy({ $0.bet != nil && $0.got != nil }) else {
        throw DomainError.missingInputs
      }

      // Without any won-tricks rule the declared Bomb stays as it is.
      if !roundConstraintsToUse.isEmpty {
        game.rounds[roundIndex].bombPlayed = roundConstraintsToUse.contains(.gotSumEqualsHandSizeMinusOne)
      }
      game.rounds[roundIndex].isFinalized = true

      // Append the next planned round, if there is one.
      let plannedHandSizes = game.plannedHandSizes
      guard plannedHandSizes.indices.contains(roundIndex + 1) else {
        // Game ends; keep currentRoundIndex at last round.
        game.currentRoundIndex = roundIndex
        return
      }

      let nextHandSize = plannedHandSizes[roundIndex + 1]
      let nextDealer = try Rules.nextDealer(
        players: game.players,
        currentDealer: game.rounds[roundIndex].dealer
      )
      let nextEntries = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, RoundEntry()) })
      let nextRound = Round(
        handSize: nextHandSize,
        dealer: nextDealer,
        entries: nextEntries,
        isFinalized: false,
        cloudCardResolved: false
      )
      game.rounds.append(nextRound)
      game.currentRoundIndex = game.rounds.count - 1
    }
  }

  /// Validates the corrected round on a copy and only then writes it back, so a failure leaves `game` untouched.
  /// Keeps `handSize`, `dealer` and `isFinalized`; other rounds and `currentRoundIndex` are not changed.
  private func applyEditFinalizedRound(
    game: inout Game,
    roundIndex: Int,
    entries: [UUID: RoundEntry],
    bombPlayed: Bool,
    cloudCardPlayed: Bool
  ) throws {
    guard (0..<game.rounds.count).contains(roundIndex) else {
      throw DomainError.invalidRoundIndex(roundIndex)
    }
    guard game.rounds[roundIndex].isFinalized else {
      throw DomainError.roundNotFinalized
    }
    if (bombPlayed && !game.specialCards.contains(.bomb)) || (cloudCardPlayed && !game.specialCards.contains(.cloud)) {
      throw DomainError.specialCardsNotEnabled
    }
    guard Set(entries.keys) == Set(game.players.map(\.id)) else {
      throw DomainError.entriesDoNotMatchPlayers
    }
    guard entries.values.allSatisfy({ $0.bet != nil && $0.got != nil }) else {
      throw DomainError.missingInputs
    }

    var edited = game.rounds[roundIndex]
    edited.entries = entries
    edited.bombPlayed = bombPlayed
    // A played Cloud card lifts the bet-sum rule (see `Constraint.GameConstraint.isSatisfied`).
    edited.cloudCardResolved = cloudCardPlayed

    // Ranges (0...handSize), bet sum (rule for this round, waived after Cloud) and won-tricks sum (minus one with Bomb).
    // The Canadian rule is not checked here: who led back then depends on earlier rounds, which may themselves be
    // waiting for a correction, and what was bet at the table has to stay recordable.
    try edited.validateConstraints(
      players: game.players,
      gameConstraints: game.gameConstraints(forRoundAt: roundIndex).filter { $0 != .leadingDealerMayNotEvenBets },
      roundConstraints: [bombPlayed ? .gotSumEqualsHandSizeMinusOne : .gotSumEqualsHandSize]
    )

    game.rounds[roundIndex] = edited
  }

  private func applyArrangeTable(game: inout Game, playerOrder: [UUID], dealer: UUID) throws {
    let roundIndex = game.currentRoundIndex
    guard game.rounds.indices.contains(roundIndex) else {
      throw DomainError.invalidRoundIndex(roundIndex)
    }
    guard !game.rounds[roundIndex].isFinalized else {
      throw DomainError.roundAlreadyFinalized
    }
    let playersByID = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, $0) })
    guard playerOrder.count == game.players.count, Set(playerOrder) == Set(playersByID.keys) else {
      throw DomainError.entriesDoNotMatchPlayers
    }
    guard playersByID[dealer] != nil else {
      throw DomainError.unknownPlayerId(dealer)
    }

    var arranged = game
    arranged.players = playerOrder.compactMap { playersByID[$0] }
    arranged.rounds[roundIndex].dealer = dealer
    // Canadian rule: bets that are all in may not suit the new dealer. (Skipped while a bet is missing.)
    if dealer != game.rounds[roundIndex].dealer {
      try arranged.rounds[roundIndex].validateConstraints(
        players: arranged.players,
        gameConstraints: arranged.gameConstraints(forRoundAt: roundIndex).filter { $0 == .leadingDealerMayNotEvenBets },
        roundConstraints: []
      )
    }
    game = arranged
  }

  private func mutateEntry(
    game: inout Game,
    playerId: UUID,
    roundIndex: Int,
    mutate: (inout RoundEntry) -> Void
  ) throws {
    guard game.players.contains(where: { $0.id == playerId }) else {
      throw DomainError.unknownPlayerId(playerId)
    }
    guard (0..<game.rounds.count).contains(roundIndex) else {
      throw DomainError.invalidRoundIndex(roundIndex)
    }
    if game.rounds[roundIndex].isFinalized {
      throw DomainError.roundAlreadyFinalized
    }
    guard var entry = game.rounds[roundIndex].entries[playerId] else {
      throw DomainError.entriesDoNotMatchPlayers
    }
    mutate(&entry)
    game.rounds[roundIndex].entries[playerId] = entry
  }

  private func validateImmediateInputs(game: Game, roundIndex: Int) throws {
    guard (0..<game.rounds.count).contains(roundIndex) else {
      throw DomainError.invalidRoundIndex(roundIndex)
    }

    let round = game.rounds[roundIndex]
    let handSize = round.handSize

    // Minimal immediate validation: range-only.
    for (pid, entry) in round.entries {
      if let bet = entry.bet, !(0...handSize).contains(bet) {
        throw DomainError.invalidBet(playerId: pid, bet: bet, handSize: handSize)
      }
      if let got = entry.got, !(0...handSize).contains(got) {
        throw DomainError.invalidGot(playerId: pid, got: got, handSize: handSize)
      }
    }
  }
}

