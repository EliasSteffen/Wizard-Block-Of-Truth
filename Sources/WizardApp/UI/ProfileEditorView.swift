import SwiftUI
import SwiftData
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Creates a player profile or changes one.
struct ProfileEditorView: View {
  /// `nil`: a new profile.
  let profile: PlayerProfile?
  let onSaved: (PlayerProfile) -> Void
  let onDeleted: () -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles
  @EnvironmentObject private var multiplayerCoordinator: MultiplayerCoordinator

  @State private var name: String
  @State private var avatar: PlayerAvatar
  @State private var color: PlayerColor
  @State private var linksPastGames = true
  /// Games someone with this name played as a guest.
  @State private var pastGameCount = 0
  @State private var hasSuggestedAppearance = false
  @State private var confirmsDeletion = false
  @State private var errorMessage: String?
  @FocusState private var isNameFocused: Bool

  /// - Parameter suggestedName: name a new profile starts with.
  init(
    profile: PlayerProfile? = nil,
    suggestedName: String = "",
    onSaved: @escaping (PlayerProfile) -> Void = { _ in },
    onDeleted: @escaping () -> Void = {}
  ) {
    self.profile = profile
    self.onSaved = onSaved
    self.onDeleted = onDeleted
    _name = State(initialValue: profile?.name ?? suggestedName)
    _avatar = State(initialValue: profile?.avatar ?? .owl)
    _color = State(initialValue: profile?.color ?? .cyan)
  }

  private var library: ProfileLibrary {
    ProfileLibrary(modelContext: modelContext, excludedGameID: multiplayerCoordinator.activeHostedGameID)
  }

  private var validName: String? {
    ProfileLinking.normalizedName(name)
  }

  private var isNameTaken: Bool {
    ProfileLinking.isNameTaken(name, in: profiles.identities, excluding: profile?.id)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 20) {
          PlayerAvatarView(
            appearance: PlayerAppearance(avatar: avatar, color: color),
            name: name,
            size: 112
          )
          .animation(.snappy, value: color)
          nameField
          if pastGameCount > 0, !isNameTaken {
            pastGames
          }
          avatarGrid
          colorRow
          if profile != nil {
            Button("UI.Profile.Delete", role: .destructive) { confirmsDeletion = true }
              .foregroundStyle(WizardColor.ember)
              .padding(.top, 8)
          }
        }
        .padding(16)
      }
      .scrollDismissesKeyboard(.interactively)
      .wizardBackground()
      .navigationTitle(profile == nil ? "UI.Profile.Editor.New" : "UI.Profile.Editor.Edit")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.RoundEditor.Save") { save() }
            .disabled(validName == nil || isNameTaken)
        }
      }
    }
    .onAppear(perform: suggestAppearance)
    .onChange(of: name, initial: true) { _, _ in
      pastGameCount = validName.flatMap { try? library.unlinkedGameCount(named: $0) } ?? 0
    }
    .confirmationDialog(
      "UI.Profile.Delete.Title",
      isPresented: $confirmsDeletion,
      titleVisibility: .visible
    ) {
      Button("UI.Profile.Delete", role: .destructive) { delete() }
      Button("UI.Common.Cancel", role: .cancel) {}
    } message: {
      Text("UI.Profile.Delete.Message")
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

  // MARK: - Fields

  private var nameField: some View {
    VStack(alignment: .leading, spacing: 6) {
      TextField("UI.Profile.Name", text: $name)
        .font(.title3.weight(.semibold))
        .multilineTextAlignment(.center)
        .foregroundStyle(WizardColor.text)
        .focused($isNameFocused)
        .autocorrectionDisabled()
        .submitLabel(.done)
#if os(iOS)
        .textInputAutocapitalization(.words)
#endif
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
        .background(WizardColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      if isNameTaken {
        Text("UI.Profile.NameTaken")
          .font(.footnote)
          .foregroundStyle(WizardColor.ember)
      }
    }
  }

  private var pastGames: some View {
    Toggle(isOn: $linksPastGames) {
      VStack(alignment: .leading, spacing: 2) {
        Text("UI.Profile.PastGames.Title")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
        Text(
          verbatim: pastGameCount == 1
            ? AppText.format(
              "UI.Profile.PastGames.One",
              fallback: "%@ already played one game without a profile.",
              validName ?? ""
            )
            : AppText.format(
              "UI.Profile.PastGames.Many",
              fallback: "%1$@ already played %2$lld games without a profile.",
              validName ?? "",
              pastGameCount
            )
        )
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .tint(WizardColor.accent)
    .wizardCard(padding: 14, fill: WizardColor.raised)
  }

  private var avatarGrid: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
      ForEach(PlayerAvatar.allCases, id: \.self) { option in
        let isSelected = option == avatar
        Button {
          avatar = option
        } label: {
          Image(option.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 38, height: 38)
            .foregroundStyle(isSelected ? WizardColor.avatarInk : WizardColor.text)
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .background(isSelected ? WizardColor.player(color) : WizardColor.raised, in: HexagonShape())
            .contentShape(HexagonShape())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: option.localizedName))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .wizardCard(padding: 14)
    .sensoryFeedback(.selection, trigger: avatar)
  }

  private var colorRow: some View {
    HStack(spacing: 8) {
      ForEach(PlayerColor.allCases, id: \.self) { option in
        let isSelected = option == color
        Button {
          color = option
        } label: {
          HexagonShape()
            .fill(WizardColor.player(option))
            .frame(width: 34, height: 38)
            .padding(5)
            .overlay {
              if isSelected {
                HexagonShape().strokeBorder(WizardColor.text, lineWidth: 2)
              }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: option.localizedName))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .wizardCard(padding: 14)
    .sensoryFeedback(.selection, trigger: color)
  }

  // MARK: - Actions

  /// A new player starts with a picture and color nobody has yet.
  private func suggestAppearance() {
    guard profile == nil, !hasSuggestedAppearance else { return }
    hasSuggestedAppearance = true
    let suggestion = PlayerAppearance.suggestion(avoiding: profiles.profiles.map(\.appearance))
    avatar = suggestion.avatar ?? avatar
    color = suggestion.color
    isNameFocused = name.isEmpty
  }

  private func save() {
    guard let validName, !isNameTaken else { return }
    let links = pastGameCount > 0 && linksPastGames
    do {
      let saved: PlayerProfile
      if let profile {
        saved = PlayerProfile(id: profile.id, name: validName, avatar: avatar, color: color)
        try library.update(saved, linkingPastGames: links)
      } else {
        saved = try library.create(name: validName, avatar: avatar, color: color, linkingPastGames: links)
      }
      multiplayerCoordinator.profileDidChange(saved.identity, profiles: try library.identities())
      onSaved(saved)
      dismiss()
    } catch {
      show(error)
    }
  }

  private func delete() {
    guard let profile else { return }
    do {
      try library.delete(profile.id)
      dismiss()
      onDeleted()
    } catch {
      show(error)
    }
  }

  private func show(_ error: Error) {
    errorMessage = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
  }
}

extension PlayerAvatar {
  /// For VoiceOver.
  var localizedName: String {
    switch self {
    case .owl:
      return AppText.string("UI.Avatar.Owl", fallback: "Owl")
    case .cat:
      return AppText.string("UI.Avatar.Cat", fallback: "Cat")
    case .fox:
      return AppText.string("UI.Avatar.Fox", fallback: "Fox")
    case .raven:
      return AppText.string("UI.Avatar.Raven", fallback: "Raven")
    case .toad:
      return AppText.string("UI.Avatar.Toad", fallback: "Toad")
    case .dragon:
      return AppText.string("UI.Avatar.Dragon", fallback: "Dragon")
    case .moon:
      return AppText.string("UI.Avatar.Moon", fallback: "Moon")
    case .star:
      return AppText.string("UI.Avatar.Star", fallback: "Star")
    case .hat:
      return AppText.string("UI.Avatar.Hat", fallback: "Wizard hat")
    case .orb:
      return AppText.string("UI.Avatar.Orb", fallback: "Crystal ball")
    case .potion:
      return AppText.string("UI.Avatar.Potion", fallback: "Potion")
    case .mushroom:
      return AppText.string("UI.Avatar.Mushroom", fallback: "Mushroom")
    }
  }
}

extension PlayerColor {
  /// For VoiceOver.
  var localizedName: String {
    switch self {
    case .cyan:
      return AppText.string("UI.Color.Cyan", fallback: "Cyan")
    case .magenta:
      return AppText.string("UI.Color.Magenta", fallback: "Magenta")
    case .amber:
      return AppText.string("UI.Color.Amber", fallback: "Amber")
    case .violet:
      return AppText.string("UI.Color.Violet", fallback: "Violet")
    case .green:
      return AppText.string("UI.Color.Green", fallback: "Green")
    case .ember:
      return AppText.string("UI.Color.Ember", fallback: "Orange")
    }
  }
}
