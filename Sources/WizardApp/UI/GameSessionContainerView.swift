import SwiftUI
import SwiftData
import WizardDomain
import WizardNet

/// Routes a game id (or a guest session id) to the right screen:
/// - guest session → waiting room / guest game,
/// - hosted lobby (session live, not started) → `MultiplayerLobbyView` inside this pushed screen; after Start it
///   switches to the game (no pop),
/// - read-only copy of a finished guest game → `GameSessionView` read-only, never hosted,
/// - unstarted multi-phone game without a running session → its lobby is opened (never single-phone entry, M1),
/// - game with cards on the phones → `CardTableView`; without a running session its table is opened again,
/// - everything else → `GameSessionView` (host or single-phone). A started, unfinished game whose session was live when
///   the app quit resumes hosting; a finished game never does (its stale record is dropped).
struct GameSessionContainerView: View {
  let gameId: UUID

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var multiplayerCoordinator: MultiplayerCoordinator
  @State private var multiplayerSheetMode: GameSessionMultiplayerSheetMode?
  /// The stored game's mode and progress (routing while no session is live), loaded once per id.
  @State private var storedGame: StoredGameSummary?
  @State private var didLoadStoredGame = false
  @State private var lobbyError: String?
  @State private var conflict: HostSessionConflict?
  /// The card table stays on screen after the last trick, although its session is over by then.
  @State private var lastCardTable: (any CardTablePlaying)?
  @State private var showsFinalStandings = false

  private struct StoredGameSummary: Equatable {
    var name: String
    var mode: GameMode
    var hasStarted: Bool
    var isFinished: Bool
    var players: [Player]
  }

  private var guestStore: MultiplayerGameStore? {
    guard let store = multiplayerCoordinator.store(for: gameId), case .guest = store.role else { return nil }
    return store
  }

  private var isHosting: Bool {
    multiplayerCoordinator.isHosting(gameID: gameId)
  }

  /// A finished game a guest kept from a host's session: strictly read-only.
  private var isReadOnlyGuestCopy: Bool {
    guestStore == nil && GuestFinishedGames.contains(gameId)
  }

  /// The hosted session of this game is live and not started yet.
  private var showsHostLobby: Bool {
    guard isHosting, let lobby = multiplayerCoordinator.hostLobbyState, lobby.gameID == gameId else { return false }
    return !lobby.hasStarted
  }

  /// Can't go on without a session: an unstarted multi-phone game belongs in the lobby, and cards are only dealt by
  /// the host.
  private var needsSession: Bool {
    guard !isHosting, let storedGame, !storedGame.isFinished else { return false }
    switch storedGame.mode {
    case .singlePhone:
      return false
    case .multiPhone:
      return !storedGame.hasStarted
    case .cardPlay:
      return true
    }
  }

  private var showsHostControls: Bool {
    guard guestStore == nil, !isReadOnlyGuestCopy, !showsHostLobby, !needsSession else { return false }
    return storedGame?.mode != .cardPlay || (isHosting && !multiplayerCoordinator.isSoloTable(gameID: gameId))
  }

  private var cardTable: (any CardTablePlaying)? {
    guard !showsFinalStandings else { return nil }
    if let live = multiplayerCoordinator.cardTable(for: gameId) { return live }
    return lastCardTable?.view.stage == .finished ? lastCardTable : nil
  }

  var body: some View {
    sessionContent
      .gameSessionHostMultiplayerToolbar(
        gameID: gameId,
        showsControls: showsHostControls,
        isHosting: isHosting,
        sheetMode: $multiplayerSheetMode
      )
      .hostSessionConflictDialog($conflict) { pending in
        multiplayerCoordinator.endSession(gameID: pending.otherGameID)
        hostAfterConflict()
      }
      .task(id: gameId) {
        prepare()
      }
      .onChange(of: cardTable.map(ObjectIdentifier.init), initial: true) {
        if let cardTable { lastCardTable = cardTable }
      }
      .onChange(of: multiplayerCoordinator.hostLobbyState?.hasStarted) { _, hasStarted in
        // Keep the routing summary current once the hosted lobby starts (so a later session end stays in the game).
        guard multiplayerCoordinator.hostLobbyState?.gameID == gameId,
              let hasStarted,
              var summary = storedGame,
              summary.hasStarted != hasStarted
        else { return }
        summary.hasStarted = hasStarted
        storedGame = summary
      }
  }

  @ViewBuilder
  private var sessionContent: some View {
    if let cardTable {
      cardTableScreen(cardTable)
    } else if let guestStore {
      if guestStore.currentGame?.hasStarted == true {
        GuestGameSessionView(store: guestStore)
      } else {
        GuestWaitingView(store: guestStore)
      }
    } else if showsHostLobby {
      MultiplayerLobbyView(
        gameID: gameId,
        onGameStarted: {},
        onSessionEnded: { dismiss() }
      )
    } else if !didLoadStoredGame && !isHosting {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .wizardBackground()
    } else if isReadOnlyGuestCopy {
      GameSessionView(gameId: gameId, isReadOnlyGuestCopy: true)
    } else if needsSession {
      sessionPlaceholder
    } else {
      GameSessionView(gameId: gameId)
    }
  }

  @ViewBuilder
  private func cardTableScreen(_ table: any CardTablePlaying) -> some View {
    if let guestStore {
      CardTableView(table: table, onShowFinalStandings: { showsFinalStandings = true }) {
        // "The game is over" would only cover the last trick.
        if guestStore.connectionState != .ended(.gameFinished) {
          GuestConnectionBannerView(store: guestStore, onClose: { dismiss() })
        }
      }
      .guestSessionLeaveControls(store: guestStore)
    } else {
      CardTableView(table: table, onShowFinalStandings: showHostedResult) {
        if let state = multiplayerCoordinator.hostLobbyState, state.gameID == gameId,
           let health = MultiPhoneHostRules.sessionHealth(for: state.listenerState) {
          HostSessionHealthBanner(health: health) {
            multiplayerCoordinator.handleScenePhase(.active)
          }
          .wizardCard(padding: 14, fill: WizardColor.raised)
        }
      }
    }
  }

  private func showHostedResult() {
    reloadStoredGame()
    showsFinalStandings = true
  }

  private var sessionPlaceholder: some View {
    ScrollView {
      WizardEmptyState(
        illustration: "scene.join",
        title: storedGame?.hasStarted == true
          ? "UI.CardTable.Closed.Title"
          : "UI.GameSession.Lobby.Unavailable.Title",
        message: storedGame?.hasStarted == true
          ? "UI.CardTable.Closed.Message"
          : "UI.GameSession.Lobby.Unavailable.Message"
      ) {
        VStack(spacing: 12) {
          if let lobbyError {
            Text(verbatim: lobbyError)
              .font(.footnote)
              .foregroundStyle(WizardColor.ember)
          }
          Button(storedGame?.hasStarted == true ? "UI.CardTable.Closed.Open" : "UI.MultiplayerLobby.Open") {
            openSession()
          }
          .buttonStyle(.wizardCompact)
        }
      }
      .padding(16)
    }
    .wizardBackground()
    .navigationTitle(storedGame?.name ?? "")
    .inlineNavigationTitle()
  }

  // MARK: - Hosting

  private func prepare() {
    reloadStoredGame()
    guard guestStore == nil, !isReadOnlyGuestCopy, let storedGame else { return }
    if storedGame.isFinished {
      // A finished game is never hosted again; drop a stale session record.
      if !isHosting, multiplayerCoordinator.hasResumableHostSession(gameID: gameId) {
        multiplayerCoordinator.endSession(gameID: gameId)
      }
      return
    }
    guard !isHosting else { return }
    if needsSession {
      openSession()
    } else if multiplayerCoordinator.hasResumableHostSession(gameID: gameId) {
      resumeSession()
    }
  }

  private func reloadStoredGame() {
    let store = GameStore(modelContext: modelContext)
    store.loadGame(id: gameId)
    storedGame = store.currentGame.map { game in
      StoredGameSummary(
        name: game.name,
        mode: game.mode,
        hasStarted: game.hasStarted,
        isFinished: HostSessionService.isGameFinished(game),
        players: game.players
      )
    }
    didLoadStoredGame = true
  }

  /// Opens the lobby of an unstarted multi-phone game, or the table of a card game: resumes the saved session (same
  /// code, guests keep their seats) or starts a new one. Only a seat with a default name takes the host's name.
  private func openSession() {
    guard let storedGame else { return }
    lobbyError = nil
    do {
      if multiplayerCoordinator.hasResumableHostSession(gameID: gameId) {
        _ = try multiplayerCoordinator.resumeHosting(gameID: gameId, modelContext: modelContext)
      } else {
        let preferredName = GuestJoinPreferences.hostDisplayName
        guard let hostSeat = CardTableStorage(modelContext: modelContext).record(gameID: gameId)?.hostSeat
          ?? MultiPhoneHostRules.defaultHostSeat(in: storedGame.players, preferredName: preferredName)
        else { return }
        _ = try multiplayerCoordinator.startHosting(
          gameID: gameId,
          modelContext: modelContext,
          hostPlayerId: hostSeat,
          hostDisplayName: preferredName
        )
      }
    } catch MultiplayerCoordinatorError.anotherSessionActive(let otherGameID, let otherGameName) {
      conflict = HostSessionConflict(otherGameID: otherGameID, otherGameName: otherGameName, retryGameID: gameId)
    } catch {
      lobbyError = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    }
  }

  /// Re-hosts a started game whose session was live when the app quit (same code, so guests reconnect).
  private func resumeSession() {
    do {
      _ = try multiplayerCoordinator.resumeHosting(gameID: gameId, modelContext: modelContext)
    } catch MultiplayerCoordinatorError.anotherSessionActive(let otherGameID, let otherGameName) {
      conflict = HostSessionConflict(otherGameID: otherGameID, otherGameName: otherGameName, retryGameID: gameId)
    } catch {
      // The game stays playable on this phone (the saved session is kept for the next attempt); the host can also
      // enable multi-phone again from the toolbar.
    }
  }

  private func hostAfterConflict() {
    guard !isHosting else { return }
    if needsSession {
      openSession()
    } else if multiplayerCoordinator.hasResumableHostSession(gameID: gameId) {
      resumeSession()
    }
  }
}
