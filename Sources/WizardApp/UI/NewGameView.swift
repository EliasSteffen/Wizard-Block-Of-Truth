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
    if mode == .cardPlay {
      table.recognizeOwnSeat(named: GuestJoinPreferences.hostDisplayName)
    }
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

  @State private var table: TableDraft
  @State private var rules: GameRules
  @State private var mode: GameMode
  @State private var name = ""
  @State private var guestName = ""
  @State private var isGuestNameTaken = false
  @State private var isChangingOwner = false
  @State private var editedProfile: NewProfile?
  @State private var errorMessage: String?
  @FocusState private var isGuestFieldFocused: Bool

  /// Who a new profile is for.
  private enum NewProfile: Identifiable {
    case own
    case other

    var id: Self { self }
  }

  /// Free seats a game with several phones starts with.
  private static let openSeatCount = 4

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
    mode.playerCounts.contains(table.seats.count) ? table.seats.count : 4
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          modeSection
          if mode == .cardPlay {
            ownerSection
          }
          if !asksWhoYouAre {
            tableSection
            rulesSection
            nameSection
          }
        }
        .padding(16)
        .animation(.snappy, value: asksWhoYouAre)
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
        if !asksWhoYouAre {
          createButton
        }
      }
    }
    .onChange(of: mode, initial: true) { _, newMode in
      modeDidChange(to: newMode)
    }
    .sheet(item: $editedProfile) { purpose in
      ProfileEditorView { profile in
        switch purpose {
        case .own:
          sitDown(as: profile)
        case .other:
          table.add(profile.identity)
        }
      }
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

  // MARK: - Mode

  private var modeSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      WizardSegments(
        "UI.NewGame.Mode.Title",
        selection: $mode,
        options: [
          (.singlePhone, "UI.NewGame.Mode.SinglePhone"),
          (.multiPhone, "UI.NewGame.Mode.MultiPhone"),
          (.cardPlay, "UI.NewGame.Mode.CardPlay"),
        ]
      )
      Text(modeHint)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var modeHint: LocalizedStringKey {
    switch mode {
    case .singlePhone:
      return "UI.NewGame.SinglePhone.Hint"
    case .multiPhone:
      return "UI.NewGame.MultiPhone.Hint"
    case .cardPlay:
      return "UI.NewGame.CardPlay.Hint"
    }
  }

  // MARK: - Who are you?

  /// With cards in the app this comes first, because the phone shows the cards of one person.
  private var asksWhoYouAre: Bool {
    mode == .cardPlay && (table.ownSeat == nil || isChangingOwner)
  }

  private var ownerSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.NewGame.Owner.Title")
      if let own = table.ownSeat, !isChangingOwner {
        HStack(spacing: 12) {
          PlayerBadge(player: own, players: table.seats)
          Text(verbatim: own.name)
            .font(.headline)
            .foregroundStyle(WizardColor.text)
          Spacer(minLength: 8)
          Button("UI.GuestSession.Edit") { isChangingOwner = true }
            .buttonStyle(.wizardCompact)
        }
        .wizardCard(padding: 14)
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 16) {
          ForEach(ownerCandidates) { profile in
            Button {
              sitDown(as: profile)
            } label: {
              ownerLabel(Text(verbatim: profile.name)) {
                PlayerAvatarView(appearance: profile.appearance, name: profile.name, size: Self.ownerSize)
              }
            }
          }
          Button {
            editedProfile = .own
          } label: {
            ownerLabel(Text("UI.NewGame.NewPlayer")) {
              HexagonShape()
                .strokeBorder(WizardColor.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                .frame(width: Self.ownerSize, height: Self.ownerSize * 1.12)
                .overlay {
                  Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(WizardColor.accent)
                }
            }
          }
        }
        .buttonStyle(.plain)
        .wizardCard(padding: 14)
        if profiles.profiles.isEmpty {
          Text("UI.NewGame.Owner.Empty")
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
        }
      }
    }
  }

  private static let ownerSize: CGFloat = 60

  private func ownerLabel(_ name: Text, @ViewBuilder picture: () -> some View) -> some View {
    VStack(spacing: 6) {
      picture()
      name
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WizardColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
  }

  /// Whoever played on this phone last, then the ones who play most.
  private var ownerCandidates: [PlayerProfile] {
    let last = GuestJoinPreferences.hostDisplayName
    let people = profilesByGames
    return people.filter { ProfileLinking.isSameName($0.name, last) }
      + people.filter { !ProfileLinking.isSameName($0.name, last) }
  }

  private func sitDown(as profile: PlayerProfile) {
    table.sitDown(as: profile.identity)
    isChangingOwner = false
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
          TableDraft.seatLimit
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
          VStack(spacing: 16) {
            SeatTableView(table: $table, purpose: needsLobby ? .newMultiPhoneGame : .newGame)
            if mode == .cardPlay, table.seats.count < mode.playerCounts.lowerBound {
              Button {
                table.fillWithComputers(upTo: mode.playerCounts.lowerBound)
              } label: {
                Label("UI.NewGame.FillWithBots", systemImage: "cpu")
              }
              .buttonStyle(.wizardSecondary)
            }
          }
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
        // Without a profile and with an own iPhone: that is an open seat.
        if mode != .cardPlay {
          guestField
        }
      }
      if needsLobby {
        Text("UI.NewGame.MultiPhone.PlayersHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      if table.seats.contains(where: \.isComputer) {
        Text("UI.NewGame.Computer.StatisticsHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
    }
  }

  /// People who can still be seated.
  private var availableProfiles: [PlayerProfile] {
    profilesByGames.filter { !table.isSeated(profileId: $0.id) }
  }

  /// Everyone with a profile, the ones who play most first.
  private var profilesByGames: [PlayerProfile] {
    let gameCounts = archive.gamesByAge
      .flatMap { $0.players.compactMap(\.profileId) }
      .reduce(into: [UUID: Int]()) { $0[$1, default: 0] += 1 }
    return profiles.profiles
      .sorted { gameCounts[$0.id, default: 0] > gameCounts[$1.id, default: 0] }
  }

  private var playerChips: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        if mode == .cardPlay {
          Button {
            table.addComputer()
          } label: {
            chipLabel("UI.CardTable.Seat.Computer")
          }
        }
        Button {
          editedProfile = .other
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
    isChangingOwner = false
    if newMode != .cardPlay {
      table.putCardsAway()
    }
    let hasOnlyOpenSeats = table.seats.count == table.openSeatIDs.count
    if newMode == .singlePhone || newMode == .cardPlay && hasOnlyOpenSeats {
      table.removeOpenSeats()
    } else if newMode == .multiPhone, table.seats.isEmpty {
      for _ in 0..<Self.openSeatCount { table.addOpenSeat() }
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
      if !table.isPlayable(in: mode) {
        Text(mode == .cardPlay ? "UI.NewGame.TooFewPlayers.Digital" : "UI.NewGame.TooFewPlayers")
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
      .disabled(!table.isPlayable(in: mode))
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
    if mode == .cardPlay, let own = table.ownSeat {
      // Decides which seat this phone gets (`MultiPhoneHostRules.defaultHostSeat`).
      GuestJoinPreferences.hostDisplayName = own.name
    }
    onCreated(gameID)
    dismiss()
  }
}

extension GameMode {
  /// "Normal", "Multi-Phone" or "Digital".
  var name: String {
    switch self {
    case .singlePhone:
      return AppText.string("UI.NewGame.Mode.SinglePhone", fallback: "Normal")
    case .multiPhone:
      return AppText.string("UI.NewGame.Mode.MultiPhone", fallback: "Multi-Phone")
    case .cardPlay:
      return AppText.string("UI.NewGame.Mode.CardPlay", fallback: "Digital")
    }
  }
}
