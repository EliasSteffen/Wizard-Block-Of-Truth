import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Bets or won tricks, one player after another: tap a number, the next player is up. Saving the last won tricks also
/// ends the round.
struct ValueEntryView: View {
  /// The live game: values of guests' phones appear while this is open.
  let game: Game
  var forecast: GameForecast?
  /// Why some players are not listed (multi-phone host).
  var note: LocalizedStringKey?
  /// Saves the values; an error stays on this screen.
  let onSave: ([GameCommand]) -> Error?

  @State private var flow: ValueEntryFlow
  @State private var errorText: String?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  init(
    flow: ValueEntryFlow,
    game: Game,
    forecast: GameForecast? = nil,
    note: LocalizedStringKey? = nil,
    onSave: @escaping ([GameCommand]) -> Error?
  ) {
    self.game = game
    self.forecast = forecast
    self.note = note
    self.onSave = onSave
    _flow = State(initialValue: flow)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 20) {
          playerStrip
          question
          NumberGrid(
            maximum: flow.handSize,
            selected: flow.selectedPlayerID.flatMap { flow.value(for: $0) },
            forbidden: flow.forbiddenValue,
            suggested: flow.remainingTricks
          ) { number in
            errorText = nil
            flow.enter(number)
          }
          hint
          if flow.kind == .wonTricks, game.specialCards.contains(.bomb) {
            BombToggle(isOn: $flow.bombPlayed)
          }
          if let note {
            Text(note)
              .font(.footnote)
              .foregroundStyle(WizardColor.muted)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .padding(20)
      }
      .scrollBounceBehavior(.basedOnSize)
      .wizardBackground()
      .navigationTitle(title)
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) { actions }
    }
    .interactiveDismissDisabled(flow.hasChanges)
    .onChange(of: game) { _, updated in
      if !flow.refresh(from: updated) { dismiss() }
    }
  }

  private var title: String {
    AppText.format(
      flow.kind == .bets ? "UI.ValueEntry.Title.Bets" : "UI.ValueEntry.Title.WonTricks",
      fallback: flow.kind == .bets ? "Round %lld: bets" : "Round %lld: won tricks",
      flow.roundIndex + 1
    )
  }

  // MARK: - Players

  private var playerStrip: some View {
    HStack(alignment: .top, spacing: 4) {
      ForEach(enteredPlayers, id: \.id) { player in
        stripCell(player)
      }
    }
  }

  private var enteredPlayers: [Player] {
    flow.playerIDs.compactMap { id in game.players.first { $0.id == id } }
  }

  private func stripCell(_ player: Player) -> some View {
    let isSelected = player.id == flow.selectedPlayerID
    let value = flow.value(for: player.id)
    return Button {
      flow.select(player.id)
    } label: {
      VStack(spacing: 5) {
        PlayerBadge(
          player: player,
          players: game.players,
          size: 40,
          isDealer: flow.round.dealer == player.id
        )
        Text(verbatim: player.name)
          .font(.caption.weight(.semibold))
          .foregroundStyle(isSelected ? WizardColor.text : WizardColor.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
        Text(verbatim: value.map(String.init) ?? (isSelected ? "?" : "–"))
          .font(WizardFont.section)
          .foregroundStyle(isSelected ? WizardColor.accent : WizardColor.text)
      }
      .padding(.vertical, 10)
      .padding(.horizontal, 2)
      .frame(maxWidth: 110)
      .background(
        isSelected ? WizardColor.raised : .clear,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: player.name))
    .accessibilityValue(Text(verbatim: value.map(String.init) ?? AppText.string("UI.Common.EmptyValue", fallback: "—")))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  // MARK: - Question

  @ViewBuilder
  private var question: some View {
    if let player = game.players.first(where: { $0.id == flow.selectedPlayerID }) {
      VStack(spacing: 6) {
        Text(verbatim: questionText(for: player))
          .font(WizardFont.title)
          .foregroundStyle(WizardColor.text)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: progressText)
          .font(.subheadline)
          .foregroundStyle(WizardColor.muted)
        aside(for: player)
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity)
    }
  }

  private func questionText(for player: Player) -> String {
    AppText.format(
      flow.kind == .bets ? "UI.ValueEntry.Question.Bets" : "UI.ValueEntry.Question.WonTricks",
      fallback: flow.kind == .bets ? "%@, how many tricks?" : "%@, how many tricks did you win?",
      player.name
    )
  }

  private var progressText: String {
    AppText.format(
      flow.kind == .bets ? "UI.ValueEntry.Progress.Bets" : "UI.ValueEntry.Progress.WonTricks",
      fallback: flow.kind == .bets ? "%1$lld of %2$lld tricks are bet so far." : "%1$lld of %2$lld tricks are entered.",
      flow.total,
      flow.target
    )
  }

  /// The orb's guess for a bet; the bet itself while entering won tricks.
  @ViewBuilder
  private func aside(for player: Player) -> some View {
    switch flow.kind {
    case .bets:
      if let guess = forecast?.players.first(where: { $0.id == player.id }), !guess.isBetPlaced,
         flow.value(for: player.id) == nil {
        Text(verbatim: AppText.format("UI.Orb.BetGuess", fallback: "The orb guesses %lld.", guess.bet))
          .font(.caption)
          .foregroundStyle(WizardColor.muted.opacity(0.8))
      }
    case .wonTricks:
      if game.areBetsRevealed(inRoundAt: flow.roundIndex), let bet = flow.round.entries[player.id]?.bet {
        Text(verbatim: AppText.format("UI.ValueEntry.OwnBet", fallback: "Bet: %lld", bet))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
      }
    }
  }

  // MARK: - Rules and actions

  @ViewBuilder
  private var hint: some View {
    if let errorText {
      WizardNote(text: errorText, tint: WizardColor.ember)
    } else if flow.isComplete, let violation = flow.violation {
      WizardNote(text: RuleTexts.failure(of: violation), tint: WizardColor.ember)
    } else if let forbidden = flow.forbiddenValue {
      WizardNote(
        text: AppText.format(
          "UI.ValueEntry.Forbidden",
          fallback: "%1$lld is off the table: the bets would add up to %2$lld.",
          forbidden,
          flow.handSize
        )
      )
    }
  }

  private var actions: some View {
    HStack(spacing: 8) {
      Button("UI.ValueEntry.Undo") {
        errorText = nil
        flow.undo()
      }
      .buttonStyle(.wizardCompact)
      .disabled(!flow.canUndo)

      Button(action: save) {
        if flow.finishesRound, game.isLastRound(at: flow.roundIndex) {
          Label { Text("UI.Button.FinishGame") } icon: { Glyph("crown") }
        } else {
          Label {
            Text(flow.kind == .bets ? "UI.ValueEntry.Save.Bets" : "UI.ValueEntry.Save.WonTricks")
          } icon: {
            Glyph(flow.kind == .bets ? "seal" : "tricks")
          }
        }
      }
      .buttonStyle(.wizardPrimary)
      .disabled(!flow.canSave)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .background(WizardColor.background)
  }

  private func save() {
    let commands = flow.commandsToSave
    guard !commands.isEmpty else {
      dismiss()
      return
    }
    if let error = onSave(commands) {
      errorText = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    } else {
      dismiss()
    }
  }
}

/// "The Bomb was played": one trick less to share in this round.
struct BombToggle: View {
  @Binding var isOn: Bool

  var body: some View {
    Toggle(isOn: $isOn) {
      HStack(spacing: 12) {
        Illustration(name: "card.bomb", width: 40, height: 40)
        VStack(alignment: .leading, spacing: 2) {
          Text("UI.GameSession.Bomb.Title")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(WizardColor.text)
          Text("UI.GameSession.Bomb.Detail")
            .font(.caption)
            .foregroundStyle(WizardColor.muted)
        }
      }
    }
    .tint(WizardColor.accent)
    .wizardCard(padding: 12)
  }
}
