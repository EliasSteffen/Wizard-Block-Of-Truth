import SwiftUI
import WizardDomain

/// The rules the block knows, to look something up at the table.
struct RulebookView: View {
  @Environment(\.locale) private var locale

  /// Round counts are given for a table of this size.
  private static let examplePlayerCount = 4

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          scoring
          section("UI.Rulebook.Tricks.Title") {
            entry(
              title: AppText.string("UI.Rulebook.Tricks.Follow.Title", fallback: "Following suit"),
              text: AppText.string(
                "UI.Rulebook.Tricks.Follow",
                fallback: "If you have the suit that was led, you have to play it. Wizards, Jesters and special cards are always allowed."
              )
            )
            entry(
              title: AppText.string("UI.Rulebook.Tricks.Winner.Title", fallback: "Who wins the trick"),
              text: AppText.string(
                "UI.Rulebook.Tricks.Winner",
                fallback: "The first Wizard, otherwise the highest trump, otherwise the highest card of the suit led."
              )
            )
            entry(
              title: AppText.string("UI.Rulebook.Tricks.Trump.Title", fallback: "Trump"),
              text: AppText.string(
                "UI.Rulebook.Tricks.Trump",
                fallback: "The suit of the card turned up after dealing. A Wizard lets the dealer pick, a Jester means no trump."
              )
            )
          }
          section("UI.Rules.SpecialCards.Title") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
              ForEach(SpecialCard.allCases, id: \.self) { card in
                specialCard(card)
              }
            }
          }
          section("UI.Rules.BetSum.Title") {
            ForEach(BetSumRule.allCases, id: \.self) { rule in
              entry(title: RuleTexts.title(of: rule), text: RuleTexts.explanation(of: rule))
            }
          }
          section("UI.Rules.Bidding.Title") {
            ForEach(BiddingStyle.allCases, id: \.self) { style in
              entry(title: RuleTexts.title(of: style), text: RuleTexts.explanation(of: style))
            }
            entry(
              title: AppText.string("UI.Rules.Foresight.Title", fallback: "Foresight"),
              text: AppText.string(
                "UI.Rules.Foresight.Explanation",
                fallback: "In rounds with one card, everyone holds it to their forehead and bets by what the others show."
              )
            )
          }
          section("UI.Rules.Length.Title") {
            ForEach([GameLength.classic, .tournament, .maximus], id: \.self) { length in
              entry(
                title: RuleTexts.title(of: length),
                text: lengthText(length)
              )
            }
            Text("UI.Rulebook.Length.Note")
              .font(.footnote)
              .foregroundStyle(WizardColor.muted)
          }
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle("UI.Tab.Rulebook")
      .toolbarTitleDisplayMode(.inlineLarge)
    }
  }

  private var scoring: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 6) {
        SectionTitle("UI.Rulebook.Scoring.Title")
        Text("UI.Rulebook.Scoring.Hit")
        Text("UI.Rulebook.Scoring.Miss")
      }
      .font(.body)
      .foregroundStyle(WizardColor.text)
      .fixedSize(horizontal: false, vertical: true)
      Glyph("target", size: 48)
        .foregroundStyle(WizardColor.accent)
    }
    .wizardCard()
  }

  private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle(title)
      content()
    }
  }

  private func entry(title: String, text: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: title)
        .font(.headline)
        .foregroundStyle(WizardColor.text)
      Text(verbatim: text)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .wizardCard(padding: 14)
    .accessibilityElement(children: .combine)
  }

  private func specialCard(_ card: SpecialCard) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Illustration(name: card.assetName, width: 92, height: 92)
        .frame(maxWidth: .infinity)
      Text(verbatim: RuleTexts.title(of: card))
        .font(WizardFont.section)
        .foregroundStyle(WizardColor.text)
      Text(verbatim: RuleTexts.explanation(of: card))
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .wizardCard(padding: 12)
    .accessibilityElement(children: .combine)
  }

  private func lengthText(_ length: GameLength) -> String {
    let rounds = RuleTexts.roundCount(length.handSizes(playerCount: Self.examplePlayerCount).count)
    return "\(rounds) · \(RuleTexts.handSizes(of: length, playerCount: Self.examplePlayerCount))"
  }
}
