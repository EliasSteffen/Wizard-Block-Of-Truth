import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif
#if canImport(WizardNet)
import WizardNet
#endif

/// Guest's game screen: read-only scoreboard, own bet / won tricks entry (with corrections while allowed), connection
/// banner, Bomb/Cloud indicator, leave controls, and the final result when the game is over.
struct GuestGameSessionView: View {
  @ObservedObject var store: MultiplayerGameStore

  private struct ShownPlayer: Identifiable {
    let id: UUID
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  /// The number tapped but not sent yet.
  @State private var draftValue: Int?
  /// The kind the guest is correcting (review → edit). A first entry needs no explicit edit mode.
  @State private var editingKind: GuestEntryKind?
  /// Error thrown while sending (e.g. not connected). The host's answer arrives in `store.lastCommandOutcome`.
  @State private var submitError: String?
  @State private var shownPlayer: ShownPlayer?

  private var guestPlayerID: UUID? {
    if case .guest(let playerId) = store.role { return playerId }
    return nil
  }

  private var isLive: Bool {
    !store.connectionState.isEnded
  }

  private var isConnected: Bool {
    store.connectionState == .connected
  }

  private var isPending: Bool {
    store.pendingCommand != nil
  }

  private var entryContext: GuestEntryContext? {
    guard let game = store.currentGame, let guestPlayerID else { return nil }
    return GuestEntryPhaseResolver.context(game: game, guestPlayerID: guestPlayerID)
  }

  private var feedbackMessage: String? {
    submitError ?? GuestCommandFeedback.message(for: store.lastCommandOutcome)
  }

  private func isFinished(_ game: Game) -> Bool {
    game.isFinished || store.connectionState == .ended(.gameFinished)
  }

  var body: some View {
    Group {
      if let game = store.currentGame {
        content(game: game)
      } else {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .wizardBackground()
    .navigationTitle(navigationTitle)
    .inlineNavigationTitle()
    .guestSessionLeaveControls(store: store)
    .keepsScreenAwake(isLive)
    .reviewPromptOnGameFinish(
      gameId: store.currentGame?.id,
      isFinished: store.currentGame.map { GuestEntryPhaseResolver.isGameFinished($0) }
    )
    .onChange(of: entryContext?.draftSeedKey) { _, _ in
      entryContextDidChange()
    }
    .onChange(of: store.lastCommandOutcome) { _, outcome in
      if outcome == .accepted {
        editingKind = nil
      }
    }
    .onAppear {
      entryContextDidChange()
    }
    .sheet(item: $shownPlayer) { player in
      if let game = store.currentGame {
        PlayerRoundHistorySheet(game: game, playerId: player.id)
      }
    }
  }

  private var navigationTitle: String {
    guard let game = store.currentGame else {
      return AppText.string("UI.GameSession.NavigationFallback", fallback: "Game")
    }
    return isFinished(game) ? game.name : GameSessionScoreboardMetrics.roundTitle(for: game)
  }

  // MARK: - Layout

  private func content(game: Game) -> some View {
    ScrollView {
      VStack(spacing: 16) {
        if isFinished(game) {
          GameOverView(game: game, history: []) { shownPlayer = ShownPlayer(id: $0) }
          if store.connectionState == .ended(.gameFinished) {
            Text("UI.GuestSession.Finished.SavedCopy")
              .font(.footnote)
              .foregroundStyle(WizardColor.muted)
              .multilineTextAlignment(.center)
          }
        } else {
          GuestConnectionBannerView(store: store, onClose: { dismiss() })
          GameSessionHeaderView(game: game)
          GuestSpecialCardsIndicator(summary: GuestSpecialCardsSummary.make(game: game))
          if isLive, let entryContext {
            entryPanel(context: entryContext)
          }
          GameSessionScoreboardView(
            game: game,
            totals: (try? game.totalPoints()) ?? [:],
            options: GameSessionScoreboardOptions(onPlayerCardTap: { shownPlayer = ShownPlayer(id: $0) })
          )
          .padding(.top, 6)
        }
      }
      .padding(16)
    }
    .safeAreaInset(edge: .bottom) {
      Group {
        if isFinished(game) {
          if store.connectionState == .ended(.gameFinished) {
            Button("UI.GuestSession.Finished.Done") { dismiss() }
              .buttonStyle(.wizardPrimary)
          }
        } else if isLive, let entryContext, let kind = enteredKind(in: entryContext) {
          submitBar(kind: kind, context: entryContext)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity)
      .background(WizardColor.background)
    }
  }

  // MARK: - Entry

  /// The kind the guest picks a number for right now: a first entry, or a correction they started.
  private func enteredKind(in context: GuestEntryContext) -> GuestEntryKind? {
    switch context.phase {
    case .enter(let kind):
      return kind
    case .review(let kind, _):
      return editingKind == kind ? kind : nil
    case .waiting, .gameFinished:
      return nil
    }
  }

  private func isCorrection(_ kind: GuestEntryKind, in context: GuestEntryContext) -> Bool {
    context.ownValue(of: kind) != nil
  }

  @ViewBuilder
  private func entryPanel(context: GuestEntryContext) -> some View {
    if let kind = enteredKind(in: context) {
      entryCard(kind: kind, context: context)
    } else {
      switch context.phase {
      case .review(let kind, let value):
        reviewCard(kind: kind, value: value)
      case .waiting:
        WizardNote(
          text: context.mustBetLast
            ? AppText.string(
              "UI.GuestSession.Waiting.BetLast",
              fallback: "You bet last in this round. Wait for the other bets."
            )
            : AppText.string("UI.GuestSession.Waiting", fallback: "You’re done. Waiting for the other players."),
          glyph: "tricks",
          tint: WizardColor.accent
        )
      case .enter, .gameFinished:
        EmptyView()
      }
    }
  }

  private func entryCard(kind: GuestEntryKind, context: GuestEntryContext) -> some View {
    let forbiddenBet = kind == .bet ? context.forbiddenBet : nil
    return VStack(spacing: 14) {
      Text(entryTitle(kind: kind, isCorrection: isCorrection(kind, in: context)))
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
        .multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)

      NumberGrid(
        maximum: context.handSize,
        selected: draftValue,
        forbidden: forbiddenBet,
        isDisabled: isPending
      ) { draftValue = $0 }

      if let forbiddenBet {
        Text(
          verbatim: AppText.format(
            "UI.GuestSession.Hint.ForbiddenBet",
            fallback: "%1$lld is not allowed – the bets may not add up to %2$lld.",
            forbiddenBet,
            context.handSize
          )
        )
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .wizardCard()
  }

  private func submitBar(kind: GuestEntryKind, context: GuestEntryContext) -> some View {
    let isForbidden = kind == .bet && draftValue != nil && draftValue == context.forbiddenBet
    let canSubmit = isConnected && !isPending && !isForbidden && draftValue != nil
      && draftValue != context.ownValue(of: kind)
    return VStack(spacing: 8) {
      feedback
      HStack(spacing: 8) {
        if isCorrection(kind, in: context) {
          Button("UI.Common.Cancel") { cancelEditing() }
            .buttonStyle(.wizardCompact)
            .disabled(isPending)
        }
        Button {
          submit(kind: kind, context: context)
        } label: {
          HStack(spacing: 8) {
            if isPending {
              ProgressView()
                .tint(WizardColor.onAccent)
            }
            Text(isPending ? "UI.GuestSession.Submit.Sending" : "UI.GuestSession.Submit")
          }
        }
        .buttonStyle(.wizardPrimary)
        .disabled(!canSubmit)
      }
    }
  }

  @ViewBuilder
  private var feedback: some View {
    if let feedbackMessage {
      Text(verbatim: feedbackMessage)
        .font(.footnote)
        .foregroundStyle(WizardColor.ember)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
  }

  /// Own value already entered and still changeable: show it with "Edit".
  private func reviewCard(kind: GuestEntryKind, value: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 0) {
          Text(kind == .bet ? "UI.GuestSession.Review.YourBet" : "UI.GuestSession.Review.YourWonTricks")
            .font(.subheadline)
            .foregroundStyle(WizardColor.muted)
          Text(verbatim: "\(value)")
            .font(WizardFont.hero)
            .foregroundStyle(WizardColor.text)
        }
        .accessibilityElement(children: .combine)
        Spacer(minLength: 8)
        Button("UI.GuestSession.Edit") { startEditing(kind: kind) }
          .buttonStyle(.wizardCompact)
          .disabled(!isConnected || isPending)
      }
      Text(kind == .bet ? "UI.GuestSession.Review.BetHint" : "UI.GuestSession.Review.WonTricksHint")
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
      feedback
    }
    .wizardCard()
  }

  private func entryTitle(kind: GuestEntryKind, isCorrection: Bool) -> LocalizedStringKey {
    switch (kind, isCorrection) {
    case (.bet, false):
      return "UI.GuestSession.EnterBet"
    case (.bet, true):
      return "UI.GuestSession.ChangeBet"
    case (.got, false):
      return "UI.GuestSession.EnterWonTricks"
    case (.got, true):
      return "UI.GuestSession.ChangeWonTricks"
    }
  }

  // MARK: - Actions

  /// New round, other kind or own value changed (L8): leave a correction, start the entry over and drop stale
  /// feedback. Other players' entries keep a draft in progress.
  private func entryContextDidChange() {
    editingKind = nil
    submitError = nil
    if store.pendingCommand == nil, store.lastCommandOutcome != nil {
      store.clearLastRejection()
    }
    reseedDraft()
  }

  private func reseedDraft() {
    guard let context = entryContext, let kind = context.phase.editableKind else { return }
    draftValue = GuestEntryPhaseResolver.initialDraft(
      kind: kind,
      ownBet: context.ownBet,
      ownGot: context.ownGot,
      handSize: context.handSize
    )
  }

  private func startEditing(kind: GuestEntryKind) {
    submitError = nil
    store.clearLastRejection()
    editingKind = kind
    reseedDraft()
  }

  private func cancelEditing() {
    submitError = nil
    store.clearLastRejection()
    editingKind = nil
    reseedDraft()
  }

  private func submit(kind: GuestEntryKind, context: GuestEntryContext) {
    guard let guestPlayerID, let draftValue else { return }
    submitError = nil
    let command: GameCommand
    switch kind {
    case .bet:
      command = .submitBet(playerId: guestPlayerID, roundIndex: context.roundIndex, bet: draftValue)
    case .got:
      command = .submitGot(playerId: guestPlayerID, roundIndex: context.roundIndex, got: draftValue)
    }
    if let error = store.applyBatch([command], validate: nil) {
      submitError = AppErrorMessage.presentableMessage(
        for: error,
        languageCode: AppLanguage.catalogLookupLanguageCode
      )
    }
  }
}
