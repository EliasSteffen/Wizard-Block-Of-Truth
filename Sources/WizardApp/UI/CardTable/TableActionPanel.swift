import SwiftUI
import WizardCardPlay
import WizardDomain

/// What the player does next. Only offers what `SeatView.options` allows.
struct TableActionPanel: View {
  let view: SeatView
  @Binding var selection: TableSelection
  let isEnabled: Bool
  /// The host may deal for a dealer who doesn't.
  let onDealForDealer: (() -> Void)?
  let onSend: (SeatAction) -> Void

  @Environment(\.locale) private var locale

  private var isWaiting: Bool { view.options == .nothing }

  var body: some View {
    VStack(spacing: 10) {
      let prompt = TableTexts.prompt(for: view)
      if !prompt.isEmpty {
        Text(verbatim: prompt)
          .font(isWaiting ? .subheadline : .headline)
          .foregroundStyle(isWaiting ? WizardColor.muted : WizardColor.text)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity)
      }
      controls
        .disabled(!isEnabled)
    }
  }

  @ViewBuilder
  private var controls: some View {
    switch view.options {
    case .nothing:
      if let onDealForDealer, case .readyToDeal = view.stage {
        dealButton(action: onDealForDealer)
      }
    case .deal:
      dealButton { onSend(.deal) }
    case .chooseTrump(let trumps):
      HStack(alignment: .top, spacing: 8) {
        ForEach(trumps, id: \.self) { trump in
          suitButton(trump) { onSend(.chooseTrump(trump)) }
        }
      }
    case .bet(let bets):
      NumberGrid(
        maximum: view.round?.handSize ?? 0,
        selected: selection.bet,
        forbidden: (0...(view.round?.handSize ?? 0)).first { !bets.contains($0) },
        isCompact: true
      ) { selection.bet = $0 }
      confirmButton
    case .declare(let declarations):
      HStack(alignment: .top, spacing: 8) {
        ForEach(declarations, id: \.self) { declaration in
          if case .suit(let suit) = declaration {
            suitButton(suit.trump) { onSend(.declare(declaration)) }
          } else {
            Button(TableTexts.name(of: declaration)) { onSend(.declare(declaration)) }
              .buttonStyle(.wizardSecondary)
          }
        }
      }
    case .changeBet(let bets):
      HStack(spacing: 8) {
        ForEach(bets, id: \.self) { bet in
          Button(AppText.format("UI.CardTable.Bet", fallback: "Bet %lld", bet)) { onSend(.changeBet(bet)) }
            .buttonStyle(.wizardSecondary)
        }
      }
    case .play, .pass, .exchange:
      if case .special(let card)? = selection.handCard {
        Text(verbatim: RuleTexts.explanation(of: card))
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      confirmButton
    }
  }

  private func dealButton(action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label { Text("UI.CardTable.Deal") } icon: { Glyph("games") }
    }
    .buttonStyle(.wizardPrimary)
  }

  private var confirmButton: some View {
    let action = selection.action(for: view.options)
    return Button(TableTexts.confirmTitle(for: view.options, selection: selection)) {
      if let action { onSend(action) }
    }
    .buttonStyle(.wizardPrimary)
    .disabled(action == nil)
  }

  private func suitButton(_ trump: Trump, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 6) {
        TrumpMark(trump: trump, size: 48)
          .overlay {
            if let suit = trump.suit {
              Image(systemName: suit.symbolName)
                .font(.system(size: 20))
                .foregroundStyle(WizardColor.avatarInk)
            }
          }
        Text(verbatim: trump.name)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      }
      .frame(maxWidth: .infinity, minHeight: 72)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: trump.name))
    .accessibilityAddTraits(.isButton)
  }
}
