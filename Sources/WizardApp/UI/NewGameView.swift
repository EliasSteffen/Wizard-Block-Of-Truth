import SwiftUI
import SwiftData
#if canImport(WizardDomain)
import WizardDomain
#endif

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

/// Seats the players, picks the rules and creates the game. With several phones the game stays unstarted and its
/// screen (`GameSessionContainerView`) opens the lobby.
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

  private var isMultiPhone: Bool { mode == .multiPhone }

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
            ]
          )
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
          LazyVGrid(
            columns: Array(
              repeating: GridItem(.flexible(), spacing: 4),
              count: table.seats.count > 4 ? 3 : max(2, table.seats.count)
            ),
            spacing: 14
          ) {
            ForEach(Array(table.seats.enumerated()), id: \.element.id) { index, seat in
              seatMenu(seat, number: index + 1)
            }
          }
        }
      }
      .wizardCard(padding: 14)
      .animation(.snappy, value: table)

      if !table.isFull {
        playerChips
        guestField
      }
      if isMultiPhone {
        Text("UI.NewGame.MultiPhone.PlayersHint")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
    }
  }

  private func seatMenu(_ seat: Player, number: Int) -> some View {
    let isOpenSeat = table.openSeatIDs.contains(seat.id)
    let isDealer = !isMultiPhone && seat.id == table.dealerID
    let title = isOpenSeat
      ? AppText.string("UI.NewGame.Seat.Open", fallback: "Open seat")
      : seat.name
    return Menu {
      if !isMultiPhone, !isDealer {
        Button {
          table.setDealer(seat.id)
        } label: {
          Label("UI.NewGame.Seat.DealsFirst.Action", systemImage: "rectangle.portrait.on.rectangle.portrait")
        }
      }
      if table.canMove(seat.id, by: -1) {
        Button {
          table.move(seat.id, by: -1)
        } label: {
          Label("UI.NewGame.Seat.Earlier", systemImage: "arrow.backward")
        }
      }
      if table.canMove(seat.id, by: 1) {
        Button {
          table.move(seat.id, by: 1)
        } label: {
          Label("UI.NewGame.Seat.Later", systemImage: "arrow.forward")
        }
      }
      Button(role: .destructive) {
        table.remove(seat.id)
      } label: {
        Label("UI.NewGame.Seat.Remove", systemImage: "minus.circle")
      }
    } label: {
      VStack(spacing: 4) {
        if isOpenSeat {
          HexagonShape()
            .strokeBorder(WizardColor.muted, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(width: 56, height: 56 * 1.12)
        } else {
          PlayerBadge(player: seat, players: table.seats, size: 56, isDealer: isDealer)
        }
        Text(verbatim: title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        Text(
          verbatim: isDealer
            ? AppText.string("UI.NewGame.Seat.DealsFirst", fallback: "deals first")
            : AppText.format("UI.NewGame.Seat.Number", fallback: "seat %lld", number)
        )
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint("UI.NewGame.Seat.AccessibilityHint")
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
        if isMultiPhone {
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
    guard newMode == .multiPhone else {
      table.removeOpenSeats()
      return
    }
    guard table.seats.isEmpty else { return }
    for _ in 0..<min(max(defaultSeatCount, 2), TableDraft.allowedPlayerCount.upperBound) {
      table.addOpenSeat()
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
          Text(isMultiPhone ? "UI.NewGame.CreateLobby" : "UI.NewGame.Deal")
        } icon: {
          Glyph(isMultiPhone ? "join" : "games")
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
    if !isMultiPhone, let dealer = table.dealerID {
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
