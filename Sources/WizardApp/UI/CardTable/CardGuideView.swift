import SwiftUI
import WizardCardPlay
import WizardDomain

/// What the cards of this game do. A card somebody tapped comes first and large.
struct CardGuideView: View {
  let specialCards: Set<SpecialCard>
  var focus: PlayingCard?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  private var cards: [PlayingCard] {
    let basicCards: [PlayingCard] = [.number(.blue, 7), .wizard(.blue), .jester(.blue)]
    return basicCards + specialCards.sortedForDisplay.map(PlayingCard.special)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          if let focus {
            CardNote(card: focus, width: 104)
              .padding(.bottom, 14)
            SectionTitle("UI.CardTable.Guide.All")
          }
          ForEach(cards, id: \.self) { card in
            CardNote(card: card, title: card.number == nil ? nil : numbersTitle)
              .wizardCard(padding: 12)
          }
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle("UI.CardTable.Guide.Title")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.Common.Done") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var numbersTitle: String {
    AppText.string("UI.CardTable.Guide.Numbers", fallback: "Numbers 1 to 13")
  }
}

/// A card with its name and what it does.
struct CardNote: View {
  let card: PlayingCard
  /// Instead of the card's name.
  var title: String?
  var width: CGFloat = 52

  @Environment(\.locale) private var locale

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      CardFaceView(card: card, width: width)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: title ?? TableTexts.name(of: card))
          .font(WizardFont.section)
          .foregroundStyle(WizardColor.text)
        Text(verbatim: TableTexts.explanation(of: card))
          .font(.subheadline)
          .foregroundStyle(WizardColor.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: "\(title ?? TableTexts.name(of: card)). \(TableTexts.explanation(of: card))"))
  }
}

#Preview("Guide") {
  CardGuideView(specialCards: SpecialCard.edition30, focus: .special(.bomb))
}
