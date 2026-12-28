import SwiftUI

struct SettingsView: View {
  @AppStorage("app.colorScheme") private var colorSchemeRaw: String = AppColorScheme.system.rawValue
  @AppStorage("app.language") private var appLanguageRaw: String = AppLanguage.system.rawValue
  @AppStorage(NewGamePreferences.seatCountKey) private var defaultSeatCount = 4
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          card("UI.Settings.Appearance.Title", footer: "UI.Settings.Appearance.Description") {
            WizardSegments(
              "UI.Settings.Appearance.Title",
              selection: Binding(
                get: { AppColorScheme(rawValue: colorSchemeRaw) ?? .system },
                set: { colorSchemeRaw = $0.rawValue }
              ),
              options: AppColorScheme.allCases.map { ($0, LocalizedStringKey($0.titleKey)) }
            )
          }
          card("UI.Settings.Language.Title", footer: "UI.Settings.Language.Description") {
            WizardSegments(
              "UI.Settings.Language.Title",
              selection: Binding(
                get: { AppLanguage(rawValue: appLanguageRaw) ?? .system },
                set: { appLanguageRaw = $0.rawValue }
              ),
              options: AppLanguage.allCases.map { ($0, LocalizedStringKey($0.titleKey)) }
            )
          }
          card("UI.NewGame.Mode.MultiPhone", footer: "UI.Settings.DefaultPlayers.Description") {
            WizardStepper(
              "UI.Settings.DefaultPlayers.Title",
              value: $defaultSeatCount,
              in: TableDraft.allowedPlayerCount
            )
          }
          card("UI.Settings.RateApp.Title", footer: "UI.Settings.RateApp.Description") {
            Link(destination: AppStoreInfo.writeReviewURL) {
              Label("UI.Settings.RateApp.Action", systemImage: "star")
                .linkRow()
            }
          }
          NavigationLink {
            AboutInfoView()
          } label: {
            HStack {
              Text("UI.Info.Title")
                .font(.headline)
                .foregroundStyle(WizardColor.text)
              Spacer(minLength: 8)
              Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WizardColor.muted)
                .accessibilityHidden(true)
            }
            .wizardCard()
          }
          .buttonStyle(.plain)
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle("UI.Settings.NavigationTitle")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.Common.Done") { dismiss() }
        }
      }
    }
    .preferredColorScheme(AppColorScheme(rawValue: colorSchemeRaw)?.colorScheme)
  }

  private func card(
    _ title: LocalizedStringKey,
    footer: LocalizedStringKey,
    @ViewBuilder content: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle(title)
      content()
      Text(footer)
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .wizardCard()
  }
}

extension View {
  /// A link on a card, tall enough to tap.
  func linkRow() -> some View {
    font(.subheadline.weight(.semibold))
      .foregroundStyle(WizardColor.accent)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }
}
