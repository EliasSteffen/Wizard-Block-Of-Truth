import SwiftUI
import SwiftData
#if canImport(Combine)
import Combine
#endif
import WizardDomain

/// Game screen for single-phone games and the multi-phone host.
///
/// While a multi-phone session is live (`liveHostStore`), the host only enters values for seats without a phone, the
/// primary action waits for guests' values, single values can be overridden from the scoreboard chips and the Bomb is
/// declared on this screen. `isReadOnlyGuestCopy` shows a guest's saved copy of a finished game without any editing.
struct GameSessionView: View {
  let gameId: UUID
  /// A finished game a guest kept from a host's session (`GuestFinishedGames`): no entries, no edits, no hosting.
  var isReadOnlyGuestCopy: Bool = false

  /// One sheet at a time.
  private enum SheetItem: Identifiable {
    case values(ValueEntryFlow, note: LocalizedStringKey?)
    case sealedBets([UUID])
    case cloudCard
    case playerHistory(UUID)
    case scoreSheet
    case tableOrder
    case trump
    case orb

    var id: String {
      switch self {
      case .values(let flow, _):
        return "values.\(flow.kind).\(flow.roundIndex)"
      case .sealedBets:
        return "sealedBets"
      case .cloudCard:
        return "cloudCard"
      case .playerHistory(let playerId):
        return "history.\(playerId)"
      case .scoreSheet:
        return "scoreSheet"
      case .tableOrder:
        return "tableOrder"
      case .trump:
        return "trump"
      case .orb:
        return "orb"
      }
    }
  }

  @Environment(\.modelContext) private var modelContext
  @Environment(GameArchive.self) private var archive
  @Environment(\.locale) private var locale
  @Environment(\.gameNavigation) private var gameNavigation
  @EnvironmentObject private var multiplayerCoordinator: MultiplayerCoordinator
  @StateObject private var storeHolder = StoreHolder()

  @State private var sheet: SheetItem?
  /// Finalizing failed because the won tricks don't add up (shown with expected vs. entered sum).
  @State private var finalizeMismatch: MultiPhoneHostRules.TrickSumMismatch?
  /// Other games of these people, for the orb.
  @State private var history: [Game] = []
  @State private var forecast: GameForecast?

  var body: some View {
    Group {
      if let game = storeHolder.store?.currentGame {
        content(game: game)
      } else if storeHolder.store?.didAttemptLoad == true {
        openError
      } else {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .task { loadIfNeeded() }
      }
    }
    .wizardBackground()
    .navigationTitle(navigationTitle)
    .inlineNavigationTitle()
    .onAppear { loadIfNeeded() }
    .alert("UI.Common.Error", isPresented: Binding(
      get: { shouldPresentGlobalErrorAlert },
      set: { newValue in if !newValue { storeHolder.store?.lastError = nil } }
    )) {
      Button("UI.Common.OK", role: .cancel) { storeHolder.store?.lastError = nil }
    } message: {
      Text(
        AppErrorMessage.presentableMessage(
          for: storeHolder.store?.lastError,
          languageCode: AppLanguage.catalogLookupLanguageCode
        )
      )
    }
    .alert(
      Text("UI.GameSession.FinalizeError.Title"),
      isPresented: Binding(
        get: { finalizeMismatch != nil },
        set: { newValue in if !newValue { finalizeMismatch = nil } }
      ),
      presenting: finalizeMismatch
    ) { _ in
      Button("UI.GameSession.FinalizeError.EditWonTricks") {
        finalizeMismatch = nil
        if let game = storeHolder.store?.currentGame {
          presentWonTricks(game: game)
        }
      }
      Button("UI.Common.OK", role: .cancel) { finalizeMismatch = nil }
    } message: { mismatch in
      Text(MultiPhoneHostRules.trickSumMismatchMessage(mismatch, languageCode: AppLanguage.catalogLookupLanguageCode))
    }
    .reviewPromptOnGameFinish(gameId: gameId, isFinished: storeHolder.store?.currentGame?.isFinished)
    .keepsScreenAwake(liveHostStore != nil)
    .onChange(of: multiplayerCoordinator.hostLobbyState?.gameID) { _, _ in
      attachMultiplayerStoreIfNeeded()
    }
  }

  /// The round while playing, the name of the game once it is over.
  private var navigationTitle: String {
    guard let game = storeHolder.store?.currentGame else {
      return AppText.string("UI.GameSession.NavigationFallback", fallback: "Game")
    }
    return game.isFinished ? game.name : GameSessionScoreboardMetrics.roundTitle(for: game)
  }

  private var openError: some View {
    VStack(spacing: 14) {
      Text("UI.GameSession.OpenError.Title")
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
      Text(openErrorDescription)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
      Button("UI.Common.Retry") { loadIfNeeded(force: true) }
        .buttonStyle(.wizardCompact)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var openErrorDescription: String {
    if let error = storeHolder.store?.lastError {
      return AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    }
    return AppText.string("UI.GameSession.OpenError.Unknown", fallback: "Unknown error.")
  }

  // MARK: - Content

  private func content(game: Game) -> some View {
    ScrollView {
      Group {
        if game.isFinished {
          finishedContent(game: game)
        } else {
          roundContent(game: game)
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 8)
      .padding(.bottom, 16)
    }
    .safeAreaInset(edge: .bottom) {
      bottomBar(game: game)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(WizardColor.background)
    }
    .toolbar {
      if !game.isFinished, game.hasStarted {
        ToolbarItem(placement: .primaryAction) {
          Button {
            sheet = .scoreSheet
          } label: {
            Label("UI.ScoreSheet.Title", systemImage: "tablecells")
          }
        }
      }
    }
    .sheet(item: $sheet) { item in
      sheetContent(item, game: game)
    }
    .onChange(of: game, initial: true) { _, updated in
      updateForecast(for: updated)
    }
    .onChange(of: archive.isLoaded) { _, _ in
      updateForecast(for: game)
    }
  }

  private func roundContent(game: Game) -> some View {
    VStack(spacing: 16) {
      GameSessionHeaderView(
        game: game,
        onDealerTap: canChangeOpenRound(of: game) ? { sheet = .tableOrder } : nil,
        onTrumpTap: canChangeOpenRound(of: game) ? { sheet = .trump } : nil
      )

      if let hostStore = liveHostStore {
        hostSessionStatus(game: game, store: hostStore)
      }

      if let note = roundNote(game: game) {
        WizardNote(text: note)
      }

      GameSessionScoreboardView(
        game: game,
        totals: (try? game.totalPoints()) ?? [:],
        options: scoreboardOptions(game: game)
      )
      .padding(.top, 6)

      if let forecast {
        OrbLine(text: OrbTexts.line(for: forecast, roundIndex: game.currentRoundIndex)) {
          sheet = .orb
        }
      }

      VStack(spacing: 0) {
        if canChangeOpenRound(of: game) {
          correctionButton("UI.GameSession.ArrangeTable", systemImage: "arrow.left.arrow.right") { sheet = .tableOrder }
        }
        if roundEditHandler != nil, game.rounds.contains(where: \.isFinalized) {
          correctionButton("UI.GameSession.CorrectRounds", systemImage: "pencil") { sheet = .scoreSheet }
        }
      }
    }
  }

  private func correctionButton(
    _ title: LocalizedStringKey,
    systemImage: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WizardColor.accent)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// Dealer, seats and trump belong to the open round; whoever may correct rounds may change them too.
  private func canChangeOpenRound(of game: Game) -> Bool {
    roundEditHandler != nil && game.currentRound?.isFinalized == false
  }

  private func finishedContent(game: Game) -> some View {
    VStack(spacing: 16) {
      GameOverView(game: game, history: history) { sheet = .playerHistory($0) }
      if isReadOnlyGuestCopy {
        footnote("UI.GameSession.GuestCopy.Note")
      } else if game.mode == .multiPhone || game.mode == .cardPlay && game.players.count(where: { !$0.isComputer }) > 1 {
        // The engine ends the session with the last round; guests keep a read-only copy.
        footnote("UI.GameSession.SessionEnded.Note")
      }
    }
  }

  private func footnote(_ key: LocalizedStringKey) -> some View {
    Text(key)
      .font(.footnote)
      .foregroundStyle(WizardColor.muted)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
  }

  /// What everybody should know right now: the number the last player may not bet, or a foresight round.
  private func roundNote(game: Game) -> String? {
    guard let round = game.currentRound, !round.isFinalized, !round.areAllBetsPlaced else { return nil }
    let missing = game.playersInBettingOrder(for: round).filter { round.entries[$0.id]?.bet == nil }
    if missing.count == 1, let forbidden = game.forbiddenBet(for: missing[0].id, inRoundAt: game.currentRoundIndex) {
      return AppText.format(
        "UI.GameSession.Note.ForbiddenBet",
        fallback: "%1$@ may not bet %2$lld. The bets would add up to %3$lld.",
        missing[0].name,
        forbidden,
        round.handSize
      )
    }
    if game.isForesightRound(at: game.currentRoundIndex) {
      return AppText.string(
        "UI.GameSession.Note.Foresight",
        fallback: "Foresight: hold your card to your forehead without looking at it."
      )
    }
    return nil
  }

  @ViewBuilder
  private func hostSessionStatus(game: Game, store: MultiplayerGameStore) -> some View {
    if let health = MultiPhoneHostRules.sessionHealth(for: store.hostListenerState) {
      HostSessionHealthBanner(health: health) {
        multiplayerCoordinator.handleScenePhase(.active)
      }
      .wizardCard(padding: 14, fill: WizardColor.raised)
    }
    HostGuestPhonesStrip(
      players: game.players,
      boundPlayerIDs: store.boundGuestPlayerIDs,
      connectedPlayerIDs: store.connectedGuestPlayerIDs
    )
  }

  // MARK: - Sheets

  @ViewBuilder
  private func sheetContent(_ item: SheetItem, game: Game) -> some View {
    switch item {
    case .values(let flow, let note):
      ValueEntryView(flow: flow, game: game, forecast: forecast, note: note) { commands in
        save(commands, kind: flow.kind, roundIndex: flow.roundIndex, requiresTrickSum: flow.requiresTrickSum)
      }
    case .sealedBets(let playerIDs):
      SealedBetsView(game: game, playerIDs: playerIDs) {
        save($0, kind: .bets, roundIndex: game.currentRoundIndex)
      }
    case .cloudCard:
      CloudCardView(game: game) { saveInline($0) }
    case .playerHistory(let playerId):
      PlayerRoundHistorySheet(game: game, playerId: playerId, applyRoundEdit: roundEditHandler)
    case .scoreSheet:
      ScoreSheetView(game: game, applyRoundEdit: roundEditHandler)
    case .tableOrder:
      TableOrderView(game: game) { saveInline($0) }
    case .trump:
      TrumpView(game: game) { saveInline($0) }
    case .orb:
      if let forecast {
        OrbForecastSheet(game: game, forecast: forecast)
      }
    }
  }

  /// Saves values together; nothing is kept when they break a rule of their round. The last won tricks also end that
  /// round, so `updated` may already be in the next one.
  private func save(
    _ commands: [GameCommand],
    kind: ValueEntryFlow.Kind,
    roundIndex index: Int,
    requiresTrickSum: Bool = false
  ) -> Error? {
    saveInline(commands) { updated in
      let round = updated.rounds[index]
      try round.validateConstraints(
        players: updated.players,
        gameConstraints: updated.gameConstraints(forRoundAt: index),
        roundConstraints: kind == .wonTricks && requiresTrickSum
          ? MultiPhoneHostRules.finalizeConstraints(for: round, bombAvailable: updated.specialCards.contains(.bomb))
          : []
      )
    }
  }

  /// Applies commands for a sheet that shows the error itself, so no alert follows once the sheet closes.
  private func saveInline(_ commands: [GameCommand], validate: ((Game) throws -> Void)? = nil) -> Error? {
    guard let store = storeHolder.store else { return storeNotReadyError }
    let error = store.applyBatch(commands, validate: validate)
    if error != nil {
      store.lastError = nil
    }
    return error
  }

  /// Corrections of finalized rounds. Host / single-phone only: guests use `GuestGameSessionView`, a guest-role store
  /// never gets a handler and a read-only copy stays as it is. On the multi-phone host the edit is broadcast. What the
  /// app dealt and counted itself needs no correction.
  private var roundEditHandler: (([GameCommand]) -> Error?)? {
    if isReadOnlyGuestCopy || storeHolder.store?.currentGame?.mode == .cardPlay { return nil }
    if let multiplayerStore = storeHolder.store as? MultiplayerGameStore, multiplayerStore.role != .host {
      return nil
    }
    return { saveInline($0) }
  }

  private var storeNotReadyError: NSError {
    NSError(
      domain: "WizardApp",
      code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: AppText.string("Error.Store.NotReady", fallback: "Store not ready."),
      ]
    )
  }

  // MARK: - Entering values

  private func scoreboardOptions(game: Game) -> GameSessionScoreboardOptions {
    let openHistory: (UUID) -> Void = { sheet = .playerHistory($0) }
    guard !isReadOnlyGuestCopy, !game.isFinished, game.currentRound?.isFinalized != true else {
      return GameSessionScoreboardOptions(onPlayerCardTap: openHistory)
    }
    if liveHostStore != nil {
      // Multi-phone host: every chip edits exactly that player's value (overrides a guest's entry explicitly).
      return GameSessionScoreboardOptions(
        onPlayerCardTap: openHistory,
        onBetChipTap: { presentBets(game: game, only: $0) },
        onWonChipTapForPlayer: { presentWonTricks(game: game, only: $0) }
      )
    }
    return GameSessionScoreboardOptions(
      onPlayerCardTap: openHistory,
      onBetChipTap: { presentBets(game: game, selecting: $0) },
      onWonChipTap: { presentWonTricks(game: game) }
    )
  }

  /// Players the entry screens list: everybody, or on the multi-phone host the seats without a phone. A guest's own
  /// value is never touched there.
  private func entryPlayerIDs(game: Game, round: Round) -> [UUID] {
    let ordered = game.playersInBettingOrder(for: round)
    guard let hostStore = liveHostStore else { return ordered.map(\.id) }
    return MultiPhoneHostRules.bulkEntryPlayers(ordered, boundPlayerIDs: hostStore.boundGuestPlayerIDs).map(\.id)
  }

  /// - Parameters:
  ///   - only: just this player (multi-phone host, also for a guest).
  ///   - selecting: everybody, starting with this player.
  private func presentBets(game: Game, only: UUID? = nil, selecting: UUID? = nil) {
    guard let round = startedRound(of: game), !round.isFinalized, let game = storeHolder.store?.currentGame else {
      return
    }
    guard game.rules.bidding == .open || game.areBetsRevealed(inRoundAt: game.currentRoundIndex) else {
      if let single = only ?? selecting {
        sheet = .sealedBets([single])
      } else {
        let missing = entryPlayerIDs(game: game, round: round).filter { round.entries[$0]?.bet == nil }
        if !missing.isEmpty { sheet = .sealedBets(missing) }
      }
      return
    }
    let playerIDs = only.map { [$0] } ?? entryPlayerIDs(game: game, round: round)
    guard var flow = ValueEntryFlow(kind: .bets, game: game, playerIDs: playerIDs) else { return }
    if let selecting { flow.select(selecting) }
    sheet = .values(flow, note: guestNote("UI.GameSession.Multiplayer.BulkBets.Note", isBulk: only == nil))
  }

  private func presentWonTricks(game: Game, only: UUID? = nil) {
    guard let round = startedRound(of: game), !round.isFinalized, let game = storeHolder.store?.currentGame else {
      return
    }
    guard round.areAllBetsPlaced else {
      presentBets(game: game, only: only)
      return
    }
    var playerIDs = only.map { [$0] } ?? entryPlayerIDs(game: game, round: round)
    if playerIDs.isEmpty {
      // Every seat has its own phone; the host opens this to correct a wrong total.
      playerIDs = game.playersInBettingOrder(for: round).map(\.id)
    }
    guard let flow = ValueEntryFlow(
      kind: .wonTricks,
      game: game,
      playerIDs: playerIDs,
      requiresTrickSum: liveHostStore == nil
    ) else { return }
    sheet = .values(flow, note: guestNote("UI.GameSession.Multiplayer.BulkWon.Note", isBulk: only == nil))
  }

  private func guestNote(_ key: LocalizedStringKey, isBulk: Bool) -> LocalizedStringKey? {
    guard isBulk, let hostStore = liveHostStore, !hostStore.boundGuestPlayerIDs.isEmpty else { return nil }
    return key
  }

  /// The open round; starts the first one for games that were saved without it.
  private func startedRound(of game: Game) -> Round? {
    if game.currentRound == nil, let dealer = game.players.first?.id {
      storeHolder.store?.apply(.startNewGame(startingDealer: dealer))
    }
    return storeHolder.store?.currentGame?.currentRound
  }

  // MARK: - Bottom bar

  @ViewBuilder
  private func bottomBar(game: Game) -> some View {
    if game.isFinished {
      finishedActions(game: game)
    } else if isReadOnlyGuestCopy {
      EmptyView()
    } else if let hostStore = liveHostStore, let round = game.currentRound {
      multiPhoneHostControls(game: game, round: round, boundPlayerIDs: hostStore.boundGuestPlayerIDs)
    } else {
      singlePhoneControls(game: game)
    }
  }

  private func finishedActions(game: Game) -> some View {
    HStack(spacing: 8) {
      if !isReadOnlyGuestCopy, let gameNavigation {
        Button {
          gameNavigation.rematch(game)
        } label: {
          Label { Text("UI.GameOver.Rematch") } icon: { Glyph("games") }
        }
        .buttonStyle(.wizardPrimary)
      }
      Button("UI.GameOver.Rounds") { sheet = .scoreSheet }
        .buttonStyle(WizardButtonStyle(kind: .secondary, fillsWidth: isReadOnlyGuestCopy))
    }
  }

  /// Single-phone (and a multi-phone game without a live session). Saving the won tricks ends the round; the button to
  /// finish it is only left for a round whose tricks came in another way (guests' phones, an older version).
  @ViewBuilder
  private func singlePhoneControls(game: Game) -> some View {
    if let round = game.currentRound, round.areAllBetsPlaced {
      if round.areAllTricksEntered {
        finalizeButton(game: game)
      } else {
        HStack(spacing: 8) {
          if offersCloud(game: game, round: round) {
            cloudButton
          }
          enterWonTricksButton(game: game)
        }
      }
    } else {
      enterBetsButton(game: game)
    }
  }

  /// Multi-phone host: bulk entry only while a seat without a phone is missing a value, otherwise a waiting state
  /// naming the guests; the Bomb is declared here (host-only, persisted so guests see it) and Cloud stays host-only.
  private func multiPhoneHostControls(game: Game, round: Round, boundPlayerIDs: Set<UUID>) -> some View {
    let step = MultiPhoneHostRules.entryStep(
      for: round,
      orderedPlayers: game.playersInBettingOrder(for: round),
      boundPlayerIDs: boundPlayerIDs
    )
    let showsCloud = offersCloud(game: game, round: round)

    return VStack(spacing: 10) {
      if game.specialCards.contains(.bomb), round.areAllBetsPlaced {
        BombToggle(isOn: Binding(
          get: { round.bombPlayed },
          set: { setBombPlayed($0, game: game) }
        ))
      }

      switch step {
      case .enter(.bets):
        enterBetsButton(game: game)
      case .enter(.wonTricks):
        HStack(spacing: 8) {
          if showsCloud {
            cloudButton
          }
          enterWonTricksButton(game: game)
        }
      case .waiting(let kind, let players):
        if kind == .wonTricks, showsCloud {
          cloudButton
        }
        waitingCard(kind: kind, players: players)
      case .finalize:
        finalizeButton(game: game)
      }
    }
  }

  private func offersCloud(game: Game, round: Round) -> Bool {
    game.specialCards.contains(.cloud) && round.areAllBetsPlaced && !round.cloudCardResolved
  }

  private func enterBetsButton(game: Game) -> some View {
    Button {
      presentBets(game: game)
    } label: {
      Label { Text("UI.Button.EnterBets") } icon: { Glyph("bid") }
    }
    .buttonStyle(.wizardPrimary)
  }

  private func enterWonTricksButton(game: Game) -> some View {
    Button {
      presentWonTricks(game: game)
    } label: {
      Label { Text("UI.Button.EnterWonTricks") } icon: { Glyph("tricks") }
    }
    .buttonStyle(.wizardPrimary)
  }

  private var cloudButton: some View {
    Button {
      sheet = .cloudCard
    } label: {
      Glyph("cloud", size: 26)
    }
    .buttonStyle(.wizardCompact)
    .accessibilityLabel("UI.Button.EnterCloudCard")
  }

  private func finalizeButton(game: Game) -> some View {
    let isLastRound = game.isLastRound(at: game.currentRoundIndex)
    return Button {
      finalizeCurrentRound(game: game)
    } label: {
      Label {
        Text(isLastRound ? "UI.Button.FinishGame" : "UI.Button.FinalizeRound")
      } icon: {
        Glyph(isLastRound ? "crown" : "seal")
      }
    }
    .buttonStyle(.wizardPrimary)
  }

  private func waitingCard(kind: MultiPhoneHostRules.EntryKind, players: [Player]) -> some View {
    let languageCode = AppLanguage.catalogLookupLanguageCode
    return VStack(spacing: 4) {
      HStack(spacing: 8) {
        ProgressView()
          .controlSize(.small)
        Text(MultiPhoneHostRules.waitingTitle(for: players, languageCode: languageCode))
          .font(.headline)
          .foregroundStyle(WizardColor.text)
      }
      Text(MultiPhoneHostRules.waitingHint(for: kind, languageCode: languageCode))
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .wizardCard(padding: 14)
    .accessibilityElement(children: .combine)
  }

  private func setBombPlayed(_ played: Bool, game: Game) {
    guard let store = storeHolder.store,
          let round = game.currentRound,
          !round.isFinalized,
          round.bombPlayed != played
    else { return }
    store.applyBatch([.setBombPlayed(roundIndex: game.currentRoundIndex, played: played)])
  }

  /// Finalizes the current round and advances to the next (or ends the game). The declared Bomb picks the won-tricks
  /// sum; if the won tricks don't add up, a fix-it alert shows expected vs. entered sum.
  private func finalizeCurrentRound(game: Game) {
    guard let store = storeHolder.store, let round = game.currentRound, !round.isFinalized else { return }
    let bombAvailable = game.specialCards.contains(.bomb)
    let constraints = MultiPhoneHostRules.finalizeConstraints(for: round, bombAvailable: bombAvailable)
    guard let error = store.applyBatch([.finalizeCurrentRound(roundConstraints: constraints)]) else { return }
    if let domainError = error as? DomainError,
       case .constraintNotSatisfied(let constraint) = domainError,
       case .round = constraint,
       let mismatch = MultiPhoneHostRules.trickSumMismatch(in: round, bombAvailable: bombAvailable) {
      store.lastError = nil
      finalizeMismatch = mismatch
    }
    // Any other error stays in `lastError` and is shown by the global alert.
  }

  // MARK: - Store

  /// The multi-phone host's store while its session is live (`nil` for single-phone games, guests, read-only copies
  /// and after the session ended).
  private var liveHostStore: MultiplayerGameStore? {
    guard !isReadOnlyGuestCopy,
          let store = storeHolder.store as? MultiplayerGameStore,
          store.role == .host,
          store.isHostSessionLive
    else { return nil }
    return store
  }

  private var shouldPresentGlobalErrorAlert: Bool {
    // Avoid presenting an alert on top of (or during dismissal of) a sheet.
    guard sheet == nil, finalizeMismatch == nil else { return false }
    return storeHolder.store?.currentGame != nil && storeHolder.store?.lastError != nil
  }

  private func attachMultiplayerStoreIfNeeded() {
    guard !isReadOnlyGuestCopy, let multiplayerStore = multiplayerCoordinator.store(for: gameId) else { return }
    storeHolder.store = multiplayerStore
  }

  private func loadIfNeeded(force: Bool = false) {
    if storeHolder.store == nil {
      if !isReadOnlyGuestCopy, let multiplayerStore = multiplayerCoordinator.store(for: gameId) {
        storeHolder.store = multiplayerStore
      } else {
        storeHolder.store = GameStore(modelContext: modelContext)
      }
      storeHolder.store?.loadGame(id: gameId)
    } else if force || storeHolder.store?.currentGame?.id != gameId {
      storeHolder.store?.loadGame(id: gameId)
    }
  }

  private func updateForecast(for game: Game) {
    history = archive.gamesByAge.filter { other in
      other.id != game.id && game.players.contains { other.seat(of: $0) != nil }
    }
    forecast = GameForecast(game: game, history: history)
  }
}

@MainActor
private final class StoreHolder: ObservableObject {
  @Published var store: (any GameStoring)? {
    didSet { bindStoreChanges() }
  }

  private var cancellable: AnyCancellable?

  private func bindStoreChanges() {
    cancellable = nil
    guard let store else { return }
    cancellable = store.objectWillChange.sink { [weak self] _ in
      self?.objectWillChange.send()
    }
  }
}
