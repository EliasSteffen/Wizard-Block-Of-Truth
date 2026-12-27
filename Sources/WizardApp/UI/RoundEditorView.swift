import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Corrects an already finalized round: every player's bet and won tricks, the trump and the special cards played,
/// so the sum checks match what really happened. Totals are derived from finalized rounds and recompute automatically.
/// Host / single-phone only — guests never get an editor.
struct RoundEditorView: View {
  let game: Game
  let roundIndex: Int
  /// Applies `.editFinalizedRound` and a changed trump (e.g. `store.applyBatch(commands)`). A returned error is shown inline and keeps
  /// the editor open; `nil` dismisses it.
  let onSave: ([GameCommand]) -> Error?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  @State private var bets: [UUID: Int]
  @State private var wonTricks: [UUID: Int]
  @State private var bombPlayed: Bool
  @State private var cloudCardPlayed: Bool
  @State private var trump: Trump?
  @State private var saveErrorText: String?

  init(game: Game, roundIndex: Int, onSave: @escaping ([GameCommand]) -> Error?) {
    self.game = game
    self.roundIndex = roundIndex
    self.onSave = onSave

    let round: Round? = game.rounds.indices.contains(roundIndex) ? game.rounds[roundIndex] : nil
    var initialBets: [UUID: Int] = [:]
    var initialWonTricks: [UUID: Int] = [:]
    for player in game.players {
      initialBets[player.id] = round?.entries[player.id]?.bet ?? 0
      initialWonTricks[player.id] = round?.entries[player.id]?.got ?? 0
    }
    _bets = State(initialValue: initialBets)
    _wonTricks = State(initialValue: initialWonTricks)
    _bombPlayed = State(initialValue: game.specialCards.contains(.bomb) && (round?.inferredBombPlayed ?? false))
    _cloudCardPlayed = State(initialValue: game.specialCards.contains(.cloud) && (round?.cloudCardResolved ?? false))
    _trump = State(initialValue: round?.trump)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(orderedPlayers, id: \.id) { player in
            playerCard(player)
          }
          VStack(alignment: .leading, spacing: 10) {
            SectionTitle("UI.GameSession.Header.Trump")
            TrumpPicker(trump: $trump)
          }
          .wizardCard(padding: 14)
          if hasBomb || hasCloud {
            specialCards
          }
          sums
          Text("UI.RoundEditor.Footer")
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle(AppText.format("UI.RoundEditor.Title", fallback: "Round %lld", roundIndex + 1))
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.RoundEditor.Save") { save() }
            .disabled(!isValid)
        }
      }
    }
    .onChange(of: bombPlayed) { _, _ in saveErrorText = nil }
    .onChange(of: cloudCardPlayed) { _, _ in saveErrorText = nil }
  }

  // MARK: - Cards

  private func playerCard(_ player: Player) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        PlayerBadge(player: player, players: game.players, size: 36, isDealer: player.id == round?.dealer)
        Text(verbatim: player.name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
      }
      WizardStepper("UI.GameSession.Entry.Bet", value: binding($bets, player.id), in: 0...handSize)
      WizardStepper("UI.GameSession.Entry.Won", value: binding($wonTricks, player.id), in: 0...handSize)
    }
    .wizardCard(padding: 14)
  }

  private var specialCards: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.RoundEditor.SpecialCards.Header")
      if hasBomb {
        Toggle("UI.RoundEditor.BombPlayed.Toggle", isOn: $bombPlayed)
      }
      if hasCloud {
        Toggle("UI.RoundEditor.CloudCardPlayed.Toggle", isOn: $cloudCardPlayed)
      }
    }
    .font(.subheadline)
    .foregroundStyle(WizardColor.text)
    .tint(WizardColor.accent)
    .wizardCard(padding: 14)
  }

  private var sums: some View {
    VStack(alignment: .leading, spacing: 8) {
      sumRow("UI.RoundEditor.BetSum.Label", total: betSum, isValid: violatedBetRule == nil)
      sumRow("UI.RoundEditor.WonSum.Label", total: wonTricksSum, isValid: isWonTricksSumValid)
      ForEach(validationMessages, id: \.self) { message in
        Text(verbatim: message)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(WizardColor.ember)
      }
    }
    .wizardCard(padding: 14, fill: WizardColor.raised)
  }

  private func sumRow(_ titleKey: LocalizedStringKey, total: Int, isValid: Bool) -> some View {
    HStack {
      Text(titleKey)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
      Spacer(minLength: 8)
      Text(verbatim: GameSessionScoreboardMetrics.progressText(total, of: handSize))
        .font(WizardFont.section)
        .foregroundStyle(isValid ? WizardColor.text : WizardColor.ember)
    }
    .accessibilityElement(children: .combine)
  }

  private func binding(_ values: Binding<[UUID: Int]>, _ playerId: UUID) -> Binding<Int> {
    Binding(
      get: { values.wrappedValue[playerId, default: 0] },
      set: { newValue in
        saveErrorText = nil
        values.wrappedValue[playerId] = newValue
      }
    )
  }

  // MARK: - Round data

  private var round: Round? {
    game.rounds.indices.contains(roundIndex) ? game.rounds[roundIndex] : nil
  }

  private var handSize: Int {
    max(0, round?.handSize ?? 0)
  }

  /// Same order as when the values were entered (dealer last).
  private var orderedPlayers: [Player] {
    guard let round else { return game.players }
    return game.playersInBettingOrder(for: round)
  }

  private var hasBomb: Bool { game.specialCards.contains(.bomb) }
  private var hasCloud: Bool { game.specialCards.contains(.cloud) }

  // MARK: - Live validation (mirrors `GameCommand.editFinalizedRound`)

  private var isBombPlayed: Bool { hasBomb && bombPlayed }
  private var isCloudCardPlayed: Bool { hasCloud && cloudCardPlayed }

  private var entries: [UUID: RoundEntry] {
    Dictionary(uniqueKeysWithValues: game.players.map { player in
      (player.id, RoundEntry(bet: bets[player.id, default: 0], got: wonTricks[player.id, default: 0]))
    })
  }

  private var betSum: Int {
    game.players.reduce(0) { $0 + bets[$1.id, default: 0] }
  }

  private var wonTricksSum: Int {
    game.players.reduce(0) { $0 + wonTricks[$1.id, default: 0] }
  }

  private var wonTricksConstraint: Constraint.RoundConstraint {
    isBombPlayed ? .gotSumEqualsHandSizeMinusOne : .gotSumEqualsHandSize
  }

  private var isWonTricksSumValid: Bool {
    wonTricksSum == (isBombPlayed ? max(0, handSize - 1) : handSize)
  }

  /// The bet rule these bets break. The Cloud changes a bet afterwards, so with it any total can be right.
  private var violatedBetRule: Constraint? {
    guard !isCloudCardPlayed, var edited = round else { return nil }
    edited.entries = entries
    do {
      try edited.validateConstraints(
        players: game.players,
        gameConstraints: game.gameConstraints(forRoundAt: roundIndex),
        roundConstraints: []
      )
      return nil
    } catch DomainError.constraintNotSatisfied(let constraint) {
      return constraint
    } catch {
      return nil
    }
  }

  private var isValid: Bool {
    round?.isFinalized == true && violatedBetRule == nil && isWonTricksSumValid
  }

  private var validationMessages: [String] {
    var messages: [String] = []
    if let violatedBetRule {
      messages.append(RuleTexts.failure(of: violatedBetRule))
    }
    if !isWonTricksSumValid {
      messages.append(RuleTexts.failure(of: .round(wonTricksConstraint)))
    }
    if let saveErrorText {
      messages.append(saveErrorText)
    }
    return messages
  }

  // MARK: - Save

  private func save() {
    saveErrorText = nil
    var commands = [
      GameCommand.editFinalizedRound(
        roundIndex: roundIndex,
        entries: entries,
        bombPlayed: isBombPlayed,
        cloudCardPlayed: isCloudCardPlayed
      )
    ]
    if trump != round?.trump {
      commands.append(.setTrump(roundIndex: roundIndex, trump: trump))
    }
    guard let error = onSave(commands) else {
      dismiss()
      return
    }
    if case DomainError.constraintNotSatisfied(let constraint) = error {
      saveErrorText = RuleTexts.failure(of: constraint)
    } else {
      saveErrorText = AppErrorMessage.presentableMessage(
        for: error,
        languageCode: AppLanguage.catalogLookupLanguageCode
      )
    }
  }
}
