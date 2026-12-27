import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// The four ready-made rule sets. None is selected when single rules were changed.
struct RulesPresetGrid: View {
  @Binding var rules: GameRules
  let playerCount: Int

  @Environment(\.locale) private var locale

  var body: some View {
    let selected = GameRulesPreset(matching: rules)
    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
      ForEach(GameRulesPreset.allCases, id: \.self) { preset in
        card(preset, isSelected: preset == selected)
      }
    }
    .sensoryFeedback(.selection, trigger: selected)
  }

  private func card(_ preset: GameRulesPreset, isSelected: Bool) -> some View {
    Button {
      rules = preset.rules
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        Glyph(RuleTexts.glyph(of: preset), size: 28)
          .foregroundStyle(WizardColor.accent)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: RuleTexts.title(of: preset))
            .font(.headline)
            .foregroundStyle(WizardColor.text)
          Text(verbatim: RuleTexts.detail(of: preset, playerCount: playerCount))
            .font(.caption)
            .foregroundStyle(WizardColor.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .multilineTextAlignment(.leading)
      .padding(12)
      .frame(maxWidth: .infinity, minHeight: 112, maxHeight: .infinity, alignment: .topLeading)
      .background(
        isSelected ? WizardColor.raised : WizardColor.card,
        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
      )
      .overlay {
        if isSelected {
          RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(WizardColor.accent, lineWidth: 2)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// Row that opens the editor and sums up the current rules.
struct RulesSummaryLabel: View {
  let rules: GameRules
  let playerCount: Int

  @Environment(\.locale) private var locale

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text("UI.Rules.Adjust")
          .font(.headline)
          .foregroundStyle(WizardColor.text)
        Text(verbatim: RuleTexts.summary(of: rules, playerCount: playerCount))
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
    }
  }
}

/// Every single rule. Lives in the navigation stack of the new game or the lobby.
struct RulesEditorView: View {
  @Binding var rules: GameRules
  let playerCount: Int
  /// Also offers the ready-made rule sets, where the screen before this one doesn't.
  var showsPresets = false

  @Environment(\.locale) private var locale

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        if showsPresets {
          RulesPresetGrid(rules: $rules, playerCount: playerCount)
        }
        betSumCard
        biddingCard
        lengthCard
        specialCardsCard
      }
      .padding(16)
    }
    .wizardBackground()
    .navigationTitle("UI.Rules.Title")
    .inlineNavigationTitle()
  }

  private var hasOneCardRound: Bool {
    rules.length.handSizes(playerCount: playerCount).contains(1)
  }

  private func explanation(_ text: String) -> some View {
    Text(verbatim: text)
      .font(.footnote)
      .foregroundStyle(WizardColor.muted)
      .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - Bets

  private var betSumCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.Rules.BetSum.Title")
      if rules.bidding == .open {
        WizardSegments(
          "UI.Rules.BetSum.Title",
          selection: Binding(
            get: { rules.betSumRule },
            set: { newValue in
              rules.betSumRule = newValue
              if newValue != .neverEven { rules.firstRoundBetSumMayEqualHandSize = false }
            }
          ),
          options: [
            (.any, "UI.Rules.BetSum.Any"),
            (.neverEven, "UI.Rules.BetSum.NeverEven"),
            (.leadingDealer, "UI.Rules.BetSum.LeadingDealer"),
          ]
        )
        explanation(RuleTexts.explanation(of: rules.betSumRule))
        if rules.betSumRule == .neverEven, hasOneCardRound {
          Toggle("UI.Rules.BetSum.OneCardExempt", isOn: $rules.firstRoundBetSumMayEqualHandSize)
            .font(.subheadline)
            .foregroundStyle(WizardColor.text)
            .tint(WizardColor.accent)
        }
      } else {
        explanation(
          AppText.string("UI.Rules.BetSum.NotWithSecretBets", fallback: "Without open bets every total is allowed.")
        )
      }
    }
    .wizardCard()
  }

  private var biddingCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.Rules.Bidding.Title")
      WizardSegments(
        "UI.Rules.Bidding.Title",
        selection: $rules.bidding,
        options: [
          (.open, "UI.Rules.Bidding.Open"),
          (.hidden, "UI.Rules.Bidding.Hidden"),
          (.secret, "UI.Rules.Bidding.Secret"),
        ]
      )
      explanation(RuleTexts.explanation(of: rules.bidding))
      if hasOneCardRound {
        Toggle(isOn: $rules.foresight) {
          VStack(alignment: .leading, spacing: 2) {
            Text("UI.Rules.Foresight.Title")
              .font(.subheadline)
              .foregroundStyle(WizardColor.text)
            Text("UI.Rules.Foresight.Explanation")
              .font(.footnote)
              .foregroundStyle(WizardColor.muted)
          }
        }
        .tint(WizardColor.accent)
      }
    }
    .wizardCard()
  }

  // MARK: - Length

  private enum LengthKind: Hashable {
    case classic
    case tournament
    case maximus
    case short
  }

  private var lengthKind: Binding<LengthKind> {
    Binding(
      get: {
        switch rules.length {
        case .classic:
          return .classic
        case .tournament:
          return .tournament
        case .maximus:
          return .maximus
        case .short:
          return .short
        }
      },
      set: { kind in
        switch kind {
        case .classic:
          rules.length = .classic
        case .tournament:
          rules.length = .tournament
        case .maximus:
          rules.length = .maximus
        case .short:
          rules.length = .short(rounds: GameLength.defaultShortRounds)
        }
      }
    )
  }

  private var lengthCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle(
        "UI.Rules.Length.Title",
        detail: RuleTexts.roundCount(rules.length.handSizes(playerCount: playerCount).count)
      )
      WizardSegments(
        "UI.Rules.Length.Title",
        selection: lengthKind,
        options: [
          (.classic, "UI.Rules.Preset.Classic"),
          (.tournament, "UI.Rules.Preset.Tournament"),
          (.maximus, "UI.Rules.Preset.Maximus"),
          (.short, "UI.Rules.Length.Short"),
        ]
      )
      explanation(RuleTexts.handSizes(of: rules.length, playerCount: playerCount))
      if case .short(let rounds) = rules.length {
        Stepper(
          value: Binding(get: { rounds }, set: { rules.length = .short(rounds: $0) }),
          in: GameLength.minimumShortRounds...max(
            GameLength.minimumShortRounds,
            GameLength.classicRounds(playerCount: playerCount)
          )
        ) {
          Text("UI.Rules.Length.Short.Rounds")
            .font(.subheadline)
            .foregroundStyle(WizardColor.text)
        }
      }
    }
    .wizardCard()
  }

  // MARK: - Special cards

  private var specialCardsCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        SectionTitle("UI.Rules.SpecialCards.Title")
        Button(rules.specialCards.isEmpty ? "UI.Rules.SpecialCards.All" : "UI.Rules.SpecialCards.None") {
          rules.specialCards = rules.specialCards.isEmpty ? SpecialCard.edition30 : []
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WizardColor.accent)
        .buttonStyle(.plain)
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], spacing: 6) {
        ForEach(SpecialCard.allCases, id: \.self) { card in
          cardButton(card)
        }
      }
      explanation(
        AppText.string(
          "UI.Rules.SpecialCards.Explanation",
          fallback: "Tap the cards that are in your deck. The Bomb and the Cloud also change what the block asks for."
        )
      )
    }
    .wizardCard()
  }

  private func cardButton(_ card: SpecialCard) -> some View {
    let isOn = rules.specialCards.contains(card)
    return Button {
      if isOn {
        rules.specialCards.remove(card)
      } else {
        rules.specialCards.insert(card)
      }
    } label: {
      VStack(spacing: 4) {
        Illustration(name: card.assetName, width: 46, height: 46)
          .opacity(isOn ? 1 : 0.4)
        Text(verbatim: RuleTexts.title(of: card))
          .font(.caption2.weight(.semibold))
          .foregroundStyle(isOn ? WizardColor.text : WizardColor.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .padding(.vertical, 8)
      .padding(.horizontal, 2)
      .frame(maxWidth: .infinity)
      .background(
        isOn ? WizardColor.raised : WizardColor.background,
        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
      )
      .overlay {
        if isOn {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(WizardColor.magenta, lineWidth: 2)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
