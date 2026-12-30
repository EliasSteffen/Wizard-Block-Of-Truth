import SwiftUI
import SwiftData
import WizardDomain

/// What the screen for a new game opens with.
struct NewGameSetup: Identifiable {
  let id = UUID()
  var table: TableDraft
  var rules: GameRules
  var mode: GameMode

  init() {
    table = TableDraft()
    rules = NewGamePreferences.lastRules()
    mode = .singlePhone
  }

  /// The same people and rules once more.
  init(repeating game: Game) {
    table = TableDraft(repeating: game)
    rules = game.rules
    mode = game.mode
  }
}

/// Seats the players, picks the rules and creates the game. When others join with their phones, the game stays
/// unstarted and its screen (`GameSessionContainerView`) opens the lobby.
struct NewGameView: View {
  let onCreated: (UUID) -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles
  @Environment(GameArchive.self) private var archive
  @AppStorage(NewGamePreferences.seatCountKey) private var defaultSeatCount = 4

  @State private var table: TableDraft
  @State private var rules: GameRules
  @State private var mode: GameMode
  @State private var name = ""
  @State private var guestName = ""
  @State private var isGuestNameTaken = false
  @State private var creatingProfile = false
  @State private var errorMessage: String?
  @FocusState private var isGuestFieldFocused: Bool

  init(setup: NewGameSetup, onCreated: @escaping (UUID) -> Void) {
    self.onCreated = onCreated
    _table = State(initialValue: setup.table)
    _rules = State(initialValue: setup.rules)
    _mode = State(initialValue: setup.mode)
  }

  /// Others join with their phones.
  private var needsLobby: Bool {
    switch mode {
    case .singlePhone:
      return false
    case .multiPhone:
      return true
    case .cardPlay:
      return !table.isSolo
    }
  }

  /// Presets describe rounds for the people at the table, and for four before anyone sits there.
  private var playerCount: Int {
    table.isPlayable ? table.seats.count : 4
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          WizardSegments(
            "UI.NewGame.Mode.Title",
            selection: $mode,
            options: [
              (.singlePhone, "UI.NewGame.Mode.SinglePhone"),
              (.multiPhone, "UI.NewGame.Mode.MultiPhone"),
              (.cardPlay, "UI.NewGame.Mode.CardPlay"),
            ]
          )
          if mode == .cardPlay {
            cardPlaySection
          }
          tableSection
          rulesSection
          nameSection
        }
        .padding(16)
      }
      .scrollDismissesKeyboard(.interactively)
      .wizardBackground()
      .navigationTitle("UI.NewGame.DefaultName")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) {
        createButton
      }
    }
    .onChange(of: mode, initial: true) { _, newMode in
      modeDidChange(to: newMode)
    }
    .sheet(isPresented: $creatingProfile) {
      ProfileEditorView { table.add($0.identity) }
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
      Text(verbatim: errorMessage ?? "")
    }
  }

  // MARK: - Cards on the phones

  private enum Opponents: Hashable {
    case phones
    case computer
  }

  private var cardPlaySection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("UI.NewGame.CardPlay.Hint")
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
      WizardSegments(
        "UI.NewGame.Opponents.Title",
        selection: opponents,
        options: [
          (.computer, "UI.NewGame.Opponents.Computer"),
          (.phones, "UI.NewGame.Opponents.Phones"),
        ]
      )
    }
  }

  private var opponents: Binding<Opponents> {
    Binding(
      get: { table.isAgainstComputer ? .computer : .phones },
      set: { opponents in
        switch opponents {
        case .phones:
          table.openComputerSeats()
        case .computer:
          table.giveOpenSeatsToComputer()
        }
      }
    )
  }

  /// The person with this phone, as in the last lobby.
  private func seatOwner() {
    let name = GuestJoinPreferences.hostDisplayName
    if let profile = profiles.profiles.first(where: { ProfileLinking.isSameName($0.name, name) }) {
      table.add(profile.identity)
    } else if table.addGuest(named: name) != nil {
      _ = table.addGuest(
        named: PlayerNaming.placeholderName(playerNumber: 1, languageCode: AppLanguage.catalogLookupLanguageCode)
      )
    }
  }

  // MARK: - Table

  private var tableSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle(
        "UI.NewGame.Table.Title",
        detail: AppText.format(
          "UI.NewGame.Table.Count",
          fallback: "%1$lld of %2$lld",
          table.seats.count,
          TableDraft.allowedPlayerCount.upperBound
        )
      )

      Group {
        if table.seats.isEmpty {
          Text("UI.NewGame.Table.Empty")
            .font(.subheadline)
            .foregroundStyle(WizardColor.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
          SeatTableView(table: $table, purpose: needsLobby ? .newMultiPhoneGame : .newGame)
        }
      }
      .wizardCard(padding: 14)
      .animation(.snappy, value: table.seats.count)

      if table.seats.count > 1 {
        Text("UI.NewGame.Table.DragHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      if !table.isFull {
        playerChips
        guestField
      }
      if mode == .multiPhone {
        Text("UI.NewGame.MultiPhone.PlayersHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      } else if table.seats.contains(where: \.isComputer) {
        Text("UI.NewGame.Computer.StatisticsHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
    }
  }

  /// People to seat, the ones who play most first.
  private var availableProfiles: [PlayerProfile] {
    let gameCounts = archive.gamesByAge
      .flatMap { $0.players.compactMap(\.profileId) }
      .reduce(into: [UUID: Int]()) { $0[$1, default: 0] += 1 }
    return profiles.profiles
      .filter { !table.isSeated(profileId: $0.id) }
      .sorted { gameCounts[$0.id, default: 0] > gameCounts[$1.id, default: 0] }
  }

  private var playerChips: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        Button {
          creatingProfile = true
        } label: {
          chipLabel("UI.NewGame.NewPlayer")
        }
        if mode != .singlePhone {
          Button {
            table.addOpenSeat()
          } label: {
            chipLabel("UI.NewGame.AddOpenSeat")
          }
        }
        if mode == .cardPlay {
          Button {
            table.addComputer()
          } label: {
            chipLabel("UI.CardTable.Seat.Computer")
          }
        }
        ForEach(availableProfiles) { profile in
          Button {
            table.add(profile.identity)
          } label: {
            HStack(spacing: 8) {
              PlayerAvatarView(appearance: profile.appearance, name: profile.name, size: 30)
              Text(verbatim: profile.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WizardColor.text)
            }
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(minHeight: 44)
            .background(WizardColor.raised, in: Capsule())
          }
        }
      }
      .buttonStyle(.plain)
    }
    .scrollIndicators(.hidden)
    .scrollClipDisabled()
    .sensoryFeedback(.selection, trigger: table.seats.count)
  }

  private func chipLabel(_ key: LocalizedStringKey) -> some View {
    Label(key, systemImage: "plus")
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(WizardColor.accent)
      .padding(.horizontal, 14)
      .frame(minHeight: 44)
      .background {
        Capsule().strokeBorder(WizardColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
      }
      .contentShape(Capsule())
  }

  private var guestField: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        TextField("UI.NewGame.Guest.Placeholder", text: $guestName)
          .focused($isGuestFieldFocused)
          .autocorrectionDisabled()
          .submitLabel(.done)
          .onSubmit(addGuest)
          .foregroundStyle(WizardColor.text)
#if os(iOS)
          .textInputAutocapitalization(.words)
#endif
        Button("UI.NewGame.Guest.Add", action: addGuest)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.accent)
          .buttonStyle(.plain)
          .disabled(ProfileLinking.normalizedName(guestName) == nil)
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 48)
      .background(WizardColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      if isGuestNameTaken {
        Text("UI.NewGame.Guest.Taken")
          .font(.footnote)
          .foregroundStyle(WizardColor.ember)
      }
    }
    .onChange(of: guestName) { _, _ in isGuestNameTaken = false }
  }

  /// Seats whoever was typed in: a saved player with that name, else a guest without a profile.
  private func addGuest() {
    if let profile = profiles.profiles.first(where: { ProfileLinking.isSameName($0.name, guestName) }),
       !table.isSeated(profileId: profile.id) {
      table.add(profile.identity)
    } else if let problem = table.addGuest(named: guestName) {
      isGuestNameTaken = problem == .taken
      return
    }
    guestName = ""
    isGuestFieldFocused = !table.isFull
  }

  private func modeDidChange(to newMode: GameMode) {
    if newMode == .singlePhone {
      table.removeOpenSeats()
    }
    if newMode != .cardPlay {
      table.removeComputers()
    }
    let seatCount = min(max(defaultSeatCount, 2), TableDraft.allowedPlayerCount.upperBound)
    switch newMode {
    case .singlePhone:
      break
    case .multiPhone:
      guard table.seats.isEmpty else { return }
      for _ in 0..<seatCount { table.addOpenSeat() }
    case .cardPlay:
      guard table.seats.allSatisfy({ table.openSeatIDs.contains($0.id) }) else { return }
      table = TableDraft()
      seatOwner()
      for _ in 1..<seatCount { table.addComputer() }
    }
  }

  // MARK: - Rules and name

  private var rulesSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.Rules.Title")
      RulesPresetGrid(rules: $rules, playerCount: playerCount)
      NavigationLink {
        RulesEditorView(rules: $rules, playerCount: playerCount)
      } label: {
        HStack(spacing: 12) {
          RulesSummaryLabel(rules: rules, playerCount: playerCount)
          Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(WizardColor.muted)
            .accessibilityHidden(true)
        }
        .wizardCard(padding: 14)
      }
      .buttonStyle(.plain)
    }
  }

  private var nameSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.NewGame.Name.Placeholder")
      TextField(
        "UI.NewGame.Name.Placeholder",
        text: $name,
        prompt: Text(verbatim: NewGamePreferences.defaultGameName(locale: locale))
      )
      .foregroundStyle(WizardColor.text)
      .submitLabel(.done)
      .padding(.horizontal, 14)
      .frame(minHeight: 48)
      .background(WizardColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
  }

  // MARK: - Create

  private var createButton: some View {
    VStack(spacing: 8) {
      if !table.isPlayable {
        Text("UI.NewGame.TooFewPlayers")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      Button {
        create()
      } label: {
        Label {
          Text(needsLobby ? "UI.NewGame.CreateLobby" : "UI.NewGame.Deal")
        } icon: {
          Glyph(needsLobby ? "join" : "games")
        }
      }
      .buttonStyle(.wizardPrimary)
      .disabled(!table.isPlayable)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity)
    .background(WizardColor.background)
  }

  private func create() {
    let players = table.players { number in
      PlayerNaming.placeholderName(playerNumber: number, languageCode: AppLanguage.catalogLookupLanguageCode)
    }
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let store = GameStore(modelContext: modelContext)
    store.createGame(
      name: trimmedName.isEmpty ? NewGamePreferences.defaultGameName(locale: locale) : trimmedName,
      mode: mode,
      players: players,
      rules: rules
    )
    if !needsLobby, let dealer = table.dealerID {
      store.apply(.startNewGame(startingDealer: dealer))
    }
    guard store.lastError == nil, let gameID = store.currentGame?.id else {
      errorMessage = AppErrorMessage.presentableMessage(
        for: store.lastError,
        languageCode: AppLanguage.catalogLookupLanguageCode
      )
      return
    }
    NewGamePreferences.saveRules(rules)
    onCreated(gameID)
    dismiss()
  }
}
