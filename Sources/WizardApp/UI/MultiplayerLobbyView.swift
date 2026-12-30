import SwiftUI
import WizardDomain
import WizardNet

/// Host lobby content without its own `NavigationStack`: it lives in a pushed screen (`GameSessionContainerView`) or
/// in a sheet's stack (`HostMultiplayerSheet`). The host arranges the seats (names of seats without a
/// phone, order, unassigning a guest's phone, their own seat), picks dealer and rules and can start at any time – not
/// every seat needs a phone (decision 3). With cards on the phones every seat needs one, or the computer.
struct MultiplayerLobbyView: View {
  let gameID: UUID
  /// The game started. The embedding screen decides what to show next (the container switches to the game by itself).
  var onGameStarted: () -> Void = {}
  /// The host ended the session from the lobby.
  var onSessionEnded: () -> Void = {}

  @EnvironmentObject private var multiplayerCoordinator: MultiplayerCoordinator
  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles

  /// Name edits that are not committed yet (committed on submit / focus loss, never per keystroke).
  @State private var nameDrafts: [UUID: String] = [:]
  @FocusState private var focusedSeat: UUID?
  /// Dealer tracked by player id, so reordering seats never changes it.
  @State private var dealerId: UUID?
  /// `nil` until changed here: the rules the game was created with.
  @State private var changedRules: GameRules?
  @State private var isEditingRules = false
  @State private var errorMessage: String?
  @State private var seatToUnassign: LobbyPlayerSlot?
  @State private var confirmsEndSession = false
#if os(iOS)
  @State private var editMode: EditMode = .inactive
#endif

  private var lobby: HostLobbyState? {
    guard let state = multiplayerCoordinator.hostLobbyState, state.gameID == gameID else { return nil }
    return state
  }

  private var canStart: Bool {
    guard let lobby else { return false }
    return !lobby.hasStarted && MultiPhoneHostRules.canStart(mode: lobby.mode, slots: lobby.slots)
  }

  private var isCardPlay: Bool { lobby?.mode == .cardPlay }

  private var rules: GameRules {
    changedRules ?? multiplayerCoordinator.store(for: gameID)?.currentGame?.rules ?? NewGamePreferences.lastRules()
  }

  private var languageCode: String? {
    AppLanguage.catalogLookupLanguageCode
  }

  var body: some View {
    Form {
      Group {
        if let lobby {
          HostSessionCodeSection(sessionCode: lobby.sessionCode)

          if let health = MultiPhoneHostRules.sessionHealth(for: lobby.listenerState) {
            Section {
              HostSessionHealthBanner(health: health) {
                multiplayerCoordinator.handleScenePhase(.active)
              }
            }
          }

          seatsSection(lobby)
          hostSeatSection(lobby)
          gameSetupSection(lobby)

          Section {
            Button(role: .destructive) {
              confirmsEndSession = true
            } label: {
              Text("UI.GameSession.EndSession.Confirm.Action")
            }
          } footer: {
            startNote(lobby)
          }
        } else {
          Section {
            ProgressView()
              .frame(maxWidth: .infinity)
          }
        }
      }
      .wizardRow()
    }
    .wizardForm()
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle("UI.MultiplayerLobby.Title")
    .inlineNavigationTitle()
#if os(iOS)
    .environment(\.editMode, $editMode)
#endif
    .safeAreaInset(edge: .bottom) {
      Button {
        startGame()
      } label: {
        Label { Text("UI.MultiplayerLobby.StartGame") } icon: { Glyph("games") }
      }
      .buttonStyle(.wizardPrimary)
      .disabled(!canStart)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(WizardColor.background)
    }
    .sheet(isPresented: $isEditingRules) {
      NavigationStack {
        RulesEditorView(
          rules: Binding(get: { rules }, set: { changedRules = $0 }),
          playerCount: lobby?.slots.count ?? 4,
          showsPresets: true
        )
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("UI.Common.Done") { isEditingRules = false }
          }
        }
      }
    }
    .keepsScreenAwake(true)
    .onChange(of: focusedSeat) { oldValue, newValue in
      // Commit when a name field loses focus.
      if let oldValue, oldValue != newValue {
        commitName(for: oldValue)
      }
    }
    .onDisappear {
      commitPendingNames()
    }
    .alert(
      "UI.Common.Error",
      isPresented: Binding(
        get: { errorMessage != nil },
        set: { isPresented in if !isPresented { errorMessage = nil } }
      )
    ) {
      Button("UI.Common.OK", role: .cancel) { errorMessage = nil }
    } message: {
      Text(errorMessage ?? "")
    }
    .seatUnassignDialog($seatToUnassign) { slot in
      _ = multiplayerCoordinator.unassignSeat(gameID: gameID, playerId: slot.playerId)
    }
    .confirmationDialog(
      "UI.GameSession.EndSession.Confirm.Title",
      isPresented: $confirmsEndSession,
      titleVisibility: .visible
    ) {
      Button("UI.GameSession.EndSession.Confirm.Action", role: .destructive) {
        endSession()
      }
      Button("UI.Common.Cancel", role: .cancel) {}
    } message: {
      Text("UI.MultiplayerLobby.EndSession.Confirm.Message")
    }
  }

  // MARK: - Seats

  private func seatsSection(_ lobby: HostLobbyState) -> some View {
    Section {
      ForEach(Array(lobby.slots.enumerated()), id: \.element.playerId) { index, slot in
        seatRow(slot, seatNumber: index + 1, lobby: lobby)
      }
      .onMove { source, destination in
        moveSeats(fromOffsets: source, toOffset: destination)
      }
      if lobby.mode == .cardPlay, lobby.slots.contains(where: \.isClaimable) {
        Button {
          for slot in lobby.slots where slot.isClaimable { setComputer(true, on: slot) }
        } label: {
          Label("UI.CardTable.Lobby.FillWithComputers", systemImage: "cpu")
        }
      }
    } header: {
      HStack {
        Text("UI.MultiplayerLobby.Seats.Header")
        Spacer()
#if os(iOS)
        Button {
          withAnimation {
            editMode = editMode.isEditing ? .inactive : .active
          }
        } label: {
          Text(
            editMode.isEditing
              ? LocalizedStringKey("UI.Common.Done")
              : LocalizedStringKey("UI.MultiplayerLobby.Seats.Reorder")
          )
        }
        .font(.caption.weight(.semibold))
        .textCase(nil)
        .disabled(lobby.hasStarted)
#endif
      }
    } footer: {
      Text(isCardPlay ? "UI.CardTable.Lobby.Seats.Footer" : "UI.MultiplayerLobby.Seats.Footer")
    }
  }

  @ViewBuilder
  private func seatRow(_ slot: LobbyPlayerSlot, seatNumber: Int, lobby: HostLobbyState) -> some View {
    let isDealer = MultiPhoneHostRules.resolvedDealerID(selected: dealerId, seatIDs: lobby.slots.map(\.playerId))
      == slot.playerId
    HStack(alignment: .center, spacing: 12) {
      if let player = lobby.players.first(where: { $0.id == slot.playerId }) {
        PlayerBadge(player: player, players: lobby.players, size: 38, isDealer: isDealer)
      }

      VStack(alignment: .leading, spacing: 4) {
        if MultiPhoneHostRules.isNameEditableByHost(slot) {
          TextField(text: nameBinding(for: slot), prompt: namePrompt(for: slot)) {
            Text(verbatim: slot.name)
          }
          .focused($focusedSeat, equals: slot.playerId)
          .submitLabel(.done)
          .onSubmit { commitName(for: slot.playerId) }
          .autocorrectionDisabled()
#if os(iOS)
          .textInputAutocapitalization(.words)
#endif
        } else {
          Text(verbatim: slot.name)
        }
        LobbySeatStatusBadge(status: MultiPhoneHostRules.deviceStatus(of: slot))
      }
      Spacer(minLength: 0)
      Menu {
        seatActions(slot, lobby: lobby)
      } label: {
        Image(systemName: "ellipsis")
          .font(.headline)
          .foregroundStyle(WizardColor.accent)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .accessibilityLabel(
        Text(verbatim: AppText.format("UI.MultiplayerLobby.Seat.Actions", fallback: "Seat of %@", slot.name))
      )
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .contain)
    .accessibilitySortPriority(Double(lobby.slots.count - seatNumber))
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      if slot.isBoundToDevice {
        Button(role: .destructive) {
          seatToUnassign = slot
        } label: {
          Label("UI.MultiplayerLobby.Seat.Kick", systemImage: "iphone.slash")
        }
      }
    }
  }

  @ViewBuilder
  private func seatActions(_ slot: LobbyPlayerSlot, lobby: HostLobbyState) -> some View {
    let ids = lobby.slots.map(\.playerId)
    if !lobby.hasStarted, MultiPhoneHostRules.isNameEditableByHost(slot) {
      let seated = Set(lobby.players.compactMap(\.profileId))
      let available = profiles.profiles.filter { !seated.contains($0.id) }
      if !available.isEmpty {
        Section("UI.MultiplayerLobby.Seat.AssignProfile") {
          ForEach(available) { profile in
            Button {
              assign(profile, to: slot)
            } label: {
              Text(verbatim: profile.name)
            }
          }
        }
      }
    }
    if lobby.mode == .cardPlay, !lobby.hasStarted {
      if slot.isClaimable {
        Button {
          setComputer(true, on: slot)
        } label: {
          Label("UI.CardTable.Lobby.ComputerPlays", systemImage: "cpu")
        }
      } else if slot.isComputer == true {
        Button {
          setComputer(false, on: slot)
        } label: {
          Label("UI.CardTable.Lobby.OpenSeat", systemImage: "iphone")
        }
      }
    }
    if !lobby.hasStarted {
      if let movedUp = MultiPhoneHostRules.movedIDs(ids, moving: slot.playerId, by: -1) {
        Button {
          reorder(movedUp)
        } label: {
          Label("UI.MultiplayerLobby.Seat.MoveUp", systemImage: "arrow.up")
        }
      }
      if let movedDown = MultiPhoneHostRules.movedIDs(ids, moving: slot.playerId, by: 1) {
        Button {
          reorder(movedDown)
        } label: {
          Label("UI.MultiplayerLobby.Seat.MoveDown", systemImage: "arrow.down")
        }
      }
    }
    if slot.isBoundToDevice {
      Button(role: .destructive) {
        seatToUnassign = slot
      } label: {
        Label("UI.MultiplayerLobby.Seat.Kick", systemImage: "iphone.slash")
      }
    }
  }

  private func nameBinding(for slot: LobbyPlayerSlot) -> Binding<String> {
    Binding(
      get: { nameDrafts[slot.playerId] ?? (slot.isPlaceholderName ? "" : slot.name) },
      set: { nameDrafts[slot.playerId] = $0 }
    )
  }

  private func namePrompt(for slot: LobbyPlayerSlot) -> Text {
    if slot.isHost {
      return Text("UI.MultiplayerLobby.HostName.Placeholder")
    }
    if slot.isPlaceholderName {
      return Text(verbatim: slot.name)
    }
    return Text("UI.MultiplayerLobby.Seat.NamePlaceholder")
  }

  // MARK: - Host seat, setup, rules, start

  private func hostSeatSection(_ lobby: HostLobbyState) -> some View {
    Section {
      Picker(
        "UI.MultiplayerLobby.HostSlot.Title",
        selection: Binding(
          get: { lobby.hostPlayerId },
          set: { moveHost(to: $0) }
        )
      ) {
        ForEach(MultiPhoneHostRules.hostSeatOptions(lobby.slots), id: \.playerId) { slot in
          Text(verbatim: slot.name).tag(slot.playerId)
        }
      }
      .pickerStyle(.menu)
    } header: {
      Text("UI.MultiplayerLobby.HostSection.Header")
    } footer: {
      Text("UI.MultiplayerLobby.HostSlot.Footer")
    }
  }

  private func gameSetupSection(_ lobby: HostLobbyState) -> some View {
    let seatIDs = lobby.slots.map(\.playerId)
    return Section {
      Picker(
        "UI.NewGame.StartingDealer.Title",
        selection: Binding(
          get: { MultiPhoneHostRules.resolvedDealerID(selected: dealerId, seatIDs: seatIDs) ?? lobby.hostPlayerId },
          set: { dealerId = $0 }
        )
      ) {
        ForEach(lobby.slots, id: \.playerId) { slot in
          Text(verbatim: slot.name).tag(slot.playerId)
        }
      }
      .pickerStyle(.menu)

      Button {
        isEditingRules = true
      } label: {
        HStack(spacing: 12) {
          RulesSummaryLabel(rules: rules, playerCount: lobby.slots.count)
          Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(WizardColor.muted)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(lobby.hasStarted)
    } header: {
      Text("UI.MultiplayerLobby.Setup.Header")
    }
  }

  private func startNote(_ lobby: HostLobbyState) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(isCardPlay ? "UI.CardTable.Lobby.Start.Footer" : "UI.MultiplayerLobby.WaitingForPlayers.Footer")
      Text(
        verbatim: AppText.format(
          "UI.MultiplayerLobby.DevicesConnected.Footer",
          fallback: "%lld of %lld devices connected",
          MultiPhoneHostRules.connectedDeviceCount(lobby.slots),
          MultiPhoneHostRules.expectedDeviceCount(lobby.slots)
        )
      )
    }
  }

  // MARK: - Actions

  private func commitPendingNames() {
    for playerId in Array(nameDrafts.keys) {
      commitName(for: playerId)
    }
  }

  private func commitName(for playerId: UUID) {
    guard let draft = nameDrafts.removeValue(forKey: playerId) else { return }
    guard let lobby, !lobby.hasStarted,
          let slot = lobby.slots.first(where: { $0.playerId == playerId }),
          // A guest took the seat meanwhile: the guest's name wins.
          MultiPhoneHostRules.isNameEditableByHost(slot)
    else { return }

    switch MultiPhoneHostRules.seatNameCommit(draft: draft, slot: slot, players: lobby.players) {
    case .unchanged, .revert:
      return
    case .rejected(let code):
      errorMessage = MultiplayerReasonText.message(for: code, languageCode: languageCode)
    case .rename(let name):
      if slot.isHost {
        multiplayerCoordinator.updateHostSlot(gameID: gameID, playerId: slot.playerId, displayName: name)
        GuestJoinPreferences.hostDisplayName = name
      } else {
        do {
          try multiplayerCoordinator.renameSeat(gameID: gameID, playerId: slot.playerId, name: name)
        } catch {
          errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: languageCode)
        }
      }
    }
  }

  private func setComputer(_ isComputer: Bool, on slot: LobbyPlayerSlot) {
    nameDrafts[slot.playerId] = nil
    do {
      try multiplayerCoordinator.setComputerSeat(gameID: gameID, playerId: slot.playerId, isComputer)
    } catch {
      errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: languageCode)
    }
  }

  /// Puts a known person on a seat without a phone. The host's own name follows their seat.
  private func assign(_ profile: PlayerProfile, to slot: LobbyPlayerSlot) {
    nameDrafts[slot.playerId] = nil
    do {
      try multiplayerCoordinator.assignProfile(gameID: gameID, playerId: slot.playerId, profile: profile.identity)
      if slot.isHost {
        multiplayerCoordinator.updateHostSlot(gameID: gameID, playerId: slot.playerId, displayName: profile.name)
        GuestJoinPreferences.hostDisplayName = profile.name
      }
    } catch {
      errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: languageCode)
    }
  }

  private func moveHost(to seat: UUID) {
    commitPendingNames()
    guard let lobby, !lobby.hasStarted, seat != lobby.hostPlayerId,
          let slot = lobby.slots.first(where: { $0.playerId == seat })
    else { return }
    // A seat that already has a name is that person: "I am Max". An open seat takes the host's name along.
    let hostName = slot.isPlaceholderName ? currentHostName(lobby) : slot.name
    if let rejection = MultiPhoneHostRules.hostSeatChangeRejection(
      to: seat,
      hostName: hostName,
      slots: lobby.slots,
      players: lobby.players
    ) {
      errorMessage = MultiplayerReasonText.message(for: rejection, languageCode: languageCode)
      return
    }
    multiplayerCoordinator.updateHostSlot(gameID: gameID, playerId: seat, displayName: hostName)
    GuestJoinPreferences.hostDisplayName = hostName
  }

  /// The host's name: their seat's name, unless that seat still has its default name.
  private func currentHostName(_ lobby: HostLobbyState) -> String {
    if let hostSlot = lobby.slots.first(where: \.isHost), !hostSlot.isPlaceholderName {
      return hostSlot.name
    }
    let stored = lobby.hostDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !stored.isEmpty { return stored }
    return AppLocalization.string("UI.MultiplayerLobby.HostDefaultName", languageCode: languageCode, fallback: "Host")
  }

  private func moveSeats(fromOffsets source: IndexSet, toOffset destination: Int) {
    guard let lobby, !lobby.hasStarted else { return }
    reorder(MultiPhoneHostRules.movedIDs(lobby.slots.map(\.playerId), fromOffsets: source, toOffset: destination))
  }

  private func reorder(_ orderedPlayerIDs: [UUID]) {
    do {
      try multiplayerCoordinator.reorderSeats(gameID: gameID, orderedPlayerIDs: orderedPlayerIDs)
    } catch {
      errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: languageCode)
    }
  }

  private func startGame() {
    commitPendingNames()
    guard let lobby, !lobby.hasStarted,
          let dealer = MultiPhoneHostRules.resolvedDealerID(selected: dealerId, seatIDs: lobby.slots.map(\.playerId))
    else { return }
    let rules = rules
    do {
      try multiplayerCoordinator.startHostedGame(
        gameID: gameID,
        startingDealerId: dealer,
        rules: rules,
        profiles: profiles.identities
      )
      NewGamePreferences.saveRules(rules)
#if os(iOS)
      editMode = .inactive
#endif
      onGameStarted()
    } catch {
      errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: languageCode)
    }
  }

  private func endSession() {
    nameDrafts = [:]
    multiplayerCoordinator.endSession(gameID: gameID)
    onSessionEnded()
  }
}
