import SwiftUI
import SwiftData
import WizardDomain

/// Start screen: live sessions, the game in progress and finished games.
struct GameListView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.locale) private var locale
  @Environment(GameArchive.self) private var archive
  @EnvironmentObject private var multiplayerCoordinator: MultiplayerCoordinator

  @State private var newGame: NewGameSetup?
  @State private var showingJoinGame = false
  /// Host the Join sheet connects to right away ("Pick a seat again" from an ended guest session).
  @State private var joinTarget: GuestJoinTarget?
  @State private var path: [UUID] = []
  @State private var searchText = ""
  @State private var showingSettings = false
  @State private var gameToDelete: GameArchive.Entry?

  /// Ended guest sessions are dropped once their screen is gone (after the pop animation).
  private static let endedSessionCleanupDelay: Duration = .milliseconds(700)
  /// Lets the pop finish before the Join sheet is presented.
  private static let joinSheetDelay: Duration = .milliseconds(450)

  var body: some View {
    NavigationStack(path: $path) {
      gamesList
        .navigationTitle("UI.GameList.NavigationTitle")
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationDestination(for: UUID.self) { id in
          GameSessionContainerView(gameId: id)
            // "Same table again" swaps the game in place: nothing of the finished one may stay.
            .id(id)
            .hidesTabBar()
        }
        .searchable(text: $searchText, prompt: Text("UI.GameList.Search.Placeholder"))
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Button {
              showingSettings = true
            } label: {
              Label("UI.Settings.NavigationTitle", systemImage: "gearshape")
            }
          }
        }
        .safeAreaInset(edge: .bottom) {
          bottomBar
        }
    }
    .environment(\.guestSessionNavigation, GuestSessionNavigation(rejoin: { openJoin(for: $0) }))
    .environment(\.gameNavigation, GameNavigation(rematch: { newGame = NewGameSetup(repeating: $0) }))
    .sheet(item: $newGame) { setup in
      NewGameView(setup: setup) { path = [$0] }
    }
    .sheet(isPresented: $showingJoinGame, onDismiss: { joinTarget = nil }) {
      JoinGameView(initialTarget: joinTarget) { path = [$0] }
    }
    .sheet(isPresented: $showingSettings) {
      SettingsView()
    }
    .onChange(of: path) { _, _ in
      scheduleEndedGuestSessionCleanup()
    }
  }

  // MARK: - List

  private var gamesList: some View {
    List {
      if searchTerm.isEmpty {
        activeSessions
        runningGames
        finishedGames
      } else {
        ForEach(foundGames) { row(for: $0) }
      }
    }
    .listStyle(.plain)
    .wizardForm()
    .overlay {
      if !searchTerm.isEmpty, foundGames.isEmpty {
        ContentUnavailableView.search(text: searchTerm)
      }
    }
    .confirmationDialog(
      "UI.GameList.Delete.Title",
      isPresented: Binding(
        get: { gameToDelete != nil },
        set: { isPresented in if !isPresented { gameToDelete = nil } }
      ),
      titleVisibility: .visible,
      presenting: gameToDelete
    ) { entry in
      Button("UI.GameList.Delete.Confirm", role: .destructive) { delete(entry.id) }
      Button("UI.Common.Cancel", role: .cancel) {}
    } message: { entry in
      Text(
        verbatim: AppText.format(
          "UI.GameList.Delete.Message",
          fallback: "“%@” also disappears from the statistics of its players.",
          entry.name
        )
      )
    }
  }

  private var searchTerm: String {
    searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// By name of the game or of someone who played.
  private var foundGames: [GameArchive.Entry] {
    archive.entries.filter { entry in
      entry.name.localizedStandardContains(searchTerm)
        || entry.game?.players.contains { $0.name.localizedStandardContains(searchTerm) } ?? false
    }
  }

  private var openGames: [GameArchive.Entry] {
    archive.entries.filter { entry in
      entry.game?.isFinished == false && entry.id != hostedSessionID
    }
  }

  private var closedGames: [GameArchive.Entry] {
    archive.entries.filter { $0.game?.isFinished != false }
  }

  /// The game this phone hosts for other phones. A table with nobody but bots is an open game like any other.
  private var hostedSessionID: UUID? {
    multiplayerCoordinator.activeHostedGameID.flatMap { multiplayerCoordinator.isSoloTable(gameID: $0) ? nil : $0 }
  }

  private var liveSessionIDs: [UUID] {
    let guests = multiplayerCoordinator.guestSessionIDs.sorted { $0.uuidString < $1.uuidString }
    return (hostedSessionID.map { [$0] } ?? []) + guests
  }

  /// Live sessions of this device with other phones: the hosted game (one at a time) and guest sessions. Guest sessions
  /// are not stored, so this row is the way back to them.
  @ViewBuilder
  private var activeSessions: some View {
    if !liveSessionIDs.isEmpty {
      header("UI.GameList.ActiveSession.Title")
      ForEach(liveSessionIDs, id: \.self) { sessionID in
        if let store = multiplayerCoordinator.store(for: sessionID) {
          Button {
            path = [sessionID]
          } label: {
            ActiveSessionRow(store: store)
          }
          .gameListRow()
        }
      }
    }
  }

  @ViewBuilder
  private var runningGames: some View {
    if let current = openGames.first, let game = current.game {
      Button {
        path = [current.id]
      } label: {
        CurrentGameCard(game: game)
      }
      .gameListRow()
      .modifier(GameRowActions { gameToDelete = current })

      if openGames.count > 1 {
        header("UI.GameList.Running.Title")
        ForEach(openGames.dropFirst()) { row(for: $0) }
      }
    } else if archive.isLoaded, archive.entries.isEmpty, liveSessionIDs.isEmpty {
      WizardEmptyState(
        illustration: "scene.emptyGames",
        title: "UI.GameList.Empty.Title",
        message: "UI.GameList.Empty.Description"
      )
      .gameListRow()
    }
  }

  @ViewBuilder
  private var finishedGames: some View {
    if !closedGames.isEmpty {
      header("UI.GameList.Finished.Title")
      ForEach(closedGames) { row(for: $0) }
    }
  }

  private func header(_ key: LocalizedStringKey) -> some View {
    SectionTitle(key)
      .padding(.top, 14)
      .gameListRow()
  }

  private func row(for entry: GameArchive.Entry) -> some View {
    Button {
      path = [entry.id]
    } label: {
      GameRow(entry: entry, isGuestCopy: GuestFinishedGames.contains(entry.id))
    }
    .gameListRow()
    .modifier(GameRowActions { gameToDelete = entry })
  }

  private var bottomBar: some View {
    HStack(spacing: 8) {
      Button {
        newGame = NewGameSetup()
      } label: {
        Label { Text("UI.GameList.NewGame.Accessibility") } icon: { Glyph("games") }
      }
      .buttonStyle(.wizardPrimary)

      Button {
        joinTarget = nil
        showingJoinGame = true
      } label: {
        Label { Text("UI.GameList.Join") } icon: { Glyph("join") }
      }
      .buttonStyle(.wizardCompact)
      .accessibilityLabel("UI.GameList.JoinGame.Accessibility")
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .background(WizardColor.background)
  }

  private func delete(_ gameID: UUID) {
    // Deleting a hosted game ends its session (guests are told) and drops a stale resume record.
    multiplayerCoordinator.endSession(gameID: gameID)
    GuestFinishedGames.remove(gameID)
    CardTableStorage(modelContext: modelContext).delete(gameID: gameID)
    let descriptor = FetchDescriptor<GameSnapshotEntity>(predicate: #Predicate { $0.id == gameID })
    guard let snapshot = try? modelContext.fetch(descriptor).first else { return }
    modelContext.delete(snapshot)
    try? modelContext.save()
  }

  // MARK: - Guest navigation

  /// "Pick a seat again" from an ended guest session: back to the list, then Join for that host.
  private func openJoin(for target: GuestJoinTarget) {
    path = []
    joinTarget = target
    Task { @MainActor in
      try? await Task.sleep(for: Self.joinSheetDelay)
      showingJoinGame = true
    }
  }

  private func scheduleEndedGuestSessionCleanup() {
    Task { @MainActor in
      try? await Task.sleep(for: Self.endedSessionCleanupDelay)
      removeEndedGuestSessions()
    }
  }

  /// Drops guest sessions that are over and no longer on screen (left, ended by the host, game finished, …).
  private func removeEndedGuestSessions() {
    for sessionID in multiplayerCoordinator.guestSessionIDs where !path.contains(sessionID) {
      guard let store = multiplayerCoordinator.store(for: sessionID), store.connectionState.isEnded else { continue }
      multiplayerCoordinator.removeGuestSession(sessionID: sessionID)
    }
  }
}

// MARK: - Row chrome

private struct GameRowActions: ViewModifier {
  let onDelete: () -> Void

  func body(content: Content) -> some View {
    content
      .swipeActions(edge: .trailing, allowsFullSwipe: false) {
        // Not `role: .destructive`: that removes the row before the deletion is confirmed.
        deleteButton.tint(.red)
      }
      .contextMenu {
        deleteButton
      }
  }

  private var deleteButton: some View {
    Button(action: onDelete) {
      Label("UI.GameList.Delete", systemImage: "trash")
    }
  }
}

extension View {
  /// Full-width row without the look of a system list.
  fileprivate func gameListRow() -> some View {
    buttonStyle(.plain)
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
  }

  /// Games use the whole screen.
  func hidesTabBar() -> some View {
#if os(iOS)
    toolbar(.hidden, for: .tabBar)
#else
    self
#endif
  }
}

// MARK: - Rows

/// The game that is still going on, large and ready to continue.
private struct CurrentGameCard: View {
  let game: Game

  @Environment(\.locale) private var locale

  var body: some View {
    let standings = game.standings
    VStack(spacing: 14) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: progress)
            .font(.subheadline)
            .foregroundStyle(WizardColor.muted)
          Text(verbatim: game.name)
            .font(WizardFont.title)
            .foregroundStyle(WizardColor.text)
            .multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
        Illustration(name: "scene.cube", width: 72, height: 72)
      }
      if game.hasStarted {
        RoundMarks(finished: game.rounds.filter(\.isFinalized).count, total: game.totalRoundsPlanned)
      }
      HStack(alignment: .top, spacing: 4) {
        ForEach(standings) { standing in
          VStack(spacing: 2) {
            PlayerBadge(
              player: standing.player,
              players: game.players,
              size: standings.count > 5 ? 36 : 44
            )
            .padding(.bottom, 4)
            Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
              .font(WizardFont.section)
              .foregroundStyle(WizardColor.text)
            Text(verbatim: standing.player.name)
              .font(.caption)
              .foregroundStyle(WizardColor.muted)
              .lineLimit(1)
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .combine)
        }
      }
      Text("UI.GameList.Continue")
        .font(.headline)
        .foregroundStyle(WizardColor.onAccent)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(WizardColor.accent, in: PointedBarShape())
    }
    .wizardCard()
  }

  private var progress: String {
    let state = game.hasStarted
      ? AppText.format(
        "UI.GameList.ActiveSession.Status.Round",
        fallback: "Round %1$lld of %2$lld",
        game.currentRoundIndex + 1,
        game.totalRoundsPlanned
      )
      : AppText.string("UI.GameList.NotStarted", fallback: "Not started yet")
    return "\(game.mode.name) · \(state)"
  }
}

private struct GameRow: View {
  let entry: GameArchive.Entry
  let isGuestCopy: Bool

  @Environment(\.locale) private var locale

  var body: some View {
    HStack(spacing: 12) {
      if let game = entry.game, let first = game.standings.first {
        PlayerBadge(player: first.player, players: game.players, size: 40)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: entry.name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        Text(verbatim: detail)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
          .multilineTextAlignment(.leading)
        if isGuestCopy {
          Text("UI.GameList.GuestCopy.Badge")
            .font(.caption.weight(.semibold))
            .foregroundStyle(WizardColor.magenta)
            .accessibilityHint(Text("UI.GameList.GuestCopy.AccessibilityHint"))
        }
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Text(entry.updatedAt.formatted(Date.FormatStyle().day().month(.abbreviated).locale(locale)))
          .foregroundStyle(WizardColor.muted)
        if let mode = entry.game?.mode {
          Text(verbatim: mode.name)
            .fontWeight(.semibold)
            .foregroundStyle(WizardColor.text)
        }
      }
      .font(.footnote)
    }
    .padding(.vertical, 4)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var detail: String {
    guard let game = entry.game else {
      return AppText.string("UI.GameList.Unreadable", fallback: "This game can’t be read.")
    }
    let playerCount = AppText.format(
      "UI.NewGame.PlayerCount.Accessibility",
      fallback: "%lld players",
      game.players.count
    )
    let state: String
    if let best = game.standings.first?.score, game.isFinished {
      let winners = game.winners.map(\.name)
      state = winners.count == 1
        ? AppText.format("UI.GameList.Winner.One", fallback: "%1$@ won with %2$lld", winners[0], best)
        : AppText.format("UI.GameList.Winner.Many", fallback: "%1$@ tied at %2$lld", AppText.list(winners), best)
    } else if game.hasStarted {
      state = AppText.format(
        "UI.GameList.ActiveSession.Status.Round",
        fallback: "Round %1$lld of %2$lld",
        game.currentRoundIndex + 1,
        game.totalRoundsPlanned
      )
    } else {
      state = AppText.string("UI.GameList.NotStarted", fallback: "Not started yet")
    }
    return "\(state) · \(playerCount)"
  }
}

/// Way back into a live session, as host or guest.
private struct ActiveSessionRow: View {
  @ObservedObject var store: MultiplayerGameStore

  @Environment(\.locale) private var locale

  var body: some View {
    HStack(spacing: 12) {
      Glyph("join", size: 28)
        .foregroundStyle(tint)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: store.currentGame?.name ?? "")
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        Text(verbatim: detail)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
        if store.role == .host {
          Text(
            verbatim: AppText.format(
              "UI.GameList.ActiveSession.PhonesConnected",
              fallback: "Phones connected: %lld",
              store.connectedGuestPlayerIDs.count
            )
          )
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
        }
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      Image(systemName: "chevron.forward")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(WizardColor.muted)
        .accessibilityHidden(true)
    }
    .wizardCard(padding: 14, fill: WizardColor.raised)
    .accessibilityElement(children: .combine)
  }

  private var detail: String {
    let state = "\(role) · \(status.localizedText)"
    return store.currentGame.map { "\($0.mode.name) · \(state)" } ?? state
  }

  private var status: ActiveSessionStatus {
    store.role == .host
      ? .host(game: store.currentGame)
      : .guest(game: store.currentGame, connectionState: store.connectionState)
  }

  private var role: String {
    guard case .guest(let playerId) = store.role else {
      return AppText.string("UI.GameList.ActiveSession.Hosting", fallback: "You’re hosting")
    }
    guard let name = store.currentGame?.players.first(where: { $0.id == playerId })?.name else {
      return AppText.string("UI.GameList.ActiveSession.Guest", fallback: "Guest")
    }
    return AppText.format("UI.GameList.ActiveSession.PlayingAs", fallback: "You play as %@", name)
  }

  private var tint: Color {
    switch status {
    case .reconnecting, .connecting:
      return WizardColor.amber
    case .ended:
      return WizardColor.ember
    case .lobby, .playing, .finished:
      return WizardColor.accent
    }
  }
}
