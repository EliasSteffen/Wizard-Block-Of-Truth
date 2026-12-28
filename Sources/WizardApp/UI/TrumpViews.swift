import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

extension Trump {
  var name: String {
    switch self {
    case .red:
      return AppText.string("UI.Trump.Red", fallback: "Red")
    case .yellow:
      return AppText.string("UI.Trump.Yellow", fallback: "Yellow")
    case .green:
      return AppText.string("UI.Trump.Green", fallback: "Green")
    case .blue:
      return AppText.string("UI.Trump.Blue", fallback: "Blue")
    case .noTrump:
      return AppText.string("UI.Trump.None", fallback: "None")
    }
  }
}

/// The suit as a small hexagon; an empty one means no trump.
struct TrumpMark: View {
  let trump: Trump
  let size: CGFloat

  var body: some View {
    ZStack {
      if let color = WizardColor.trump(trump) {
        HexagonShape().fill(color)
      } else {
        HexagonShape().strokeBorder(WizardColor.muted, lineWidth: max(1.5, size / 14))
      }
    }
    .frame(width: size, height: size)
    .accessibilityElement()
    .accessibilityLabel(
      Text(verbatim: AppText.format("UI.Trump.AccessibilityLabel", fallback: "Trump: %@", trump.name))
    )
  }
}

/// All suits in a row. Tapping the chosen one again removes it.
struct TrumpPicker: View {
  @Binding var trump: Trump?

  @Environment(\.locale) private var locale

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      ForEach(Trump.allCases, id: \.self) { option in
        let isSelected = option == trump
        Button {
          trump = isSelected ? nil : option
        } label: {
          VStack(spacing: 6) {
            TrumpMark(trump: option, size: 44)
              .padding(5)
              .overlay {
                if isSelected {
                  HexagonShape().strokeBorder(WizardColor.text, lineWidth: 2)
                }
              }
            Text(verbatim: option.name)
              .font(.footnote.weight(isSelected ? .bold : .regular))
              .foregroundStyle(isSelected ? WizardColor.text : WizardColor.muted)
              .lineLimit(1)
              .minimumScaleFactor(0.6)
          }
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: option.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
      }
    }
  }
}

/// Notes the trump of the open round: one tap and the sheet is gone.
struct TrumpView: View {
  let game: Game
  /// Saves the trump; an error stays on this screen.
  let onSave: ([GameCommand]) -> Error?

  @State private var errorText: String?
  @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 190

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 14) {
          TrumpPicker(trump: Binding(get: { game.currentRound?.trump }, set: save))
          if let errorText {
            WizardNote(text: errorText, tint: WizardColor.ember)
          }
        }
        .padding(20)
      }
      .scrollBounceBehavior(.basedOnSize)
      .wizardBackground()
      .navigationTitle(
        AppText.format("UI.Trump.Title", fallback: "Round %lld: trump", game.currentRoundIndex + 1)
      )
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
    }
    .presentationDetents([.height(height)])
  }

  private func save(_ trump: Trump?) {
    if let error = onSave([.setTrump(roundIndex: game.currentRoundIndex, trump: trump)]) {
      errorText = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    } else {
      dismiss()
    }
  }
}
