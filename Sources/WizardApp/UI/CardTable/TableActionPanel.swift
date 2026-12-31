import SwiftUI
import WizardCardPlay
import WizardDomain

/// What the player has to decide besides playing a card, which happens in the hand. Only offers what `SeatView.options`
/// allows, and takes no space while there is nothing to decide.
struct TableActionPanel: View {
  let view: SeatView
  /// The screen still shows what happened before.
  let isPaused: Bool
  let selection: TableSelection
  let isEnabled: Bool
  let onSend: (SeatAction) -> Void

  @Environment(\.locale) private var locale

  /// The own bet is still to come.
  private var isBeforeOwnBet: Bool {
    view.stage.isBeforeFirstTrick && view.seats[view.seat]?.hasBet == false
  }

  var body: some View {
    VStack(spacing: 10) {
      if view.options.bets == nil, let prompt = TableTexts.prompt(for: view) {
        Text(verbatim: prompt)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity)
      }
      controls
        .disabled(!isEnabled)
    }
    // Already in its place, so that nothing jumps.
    .opacity(isPaused ? 0 : 1)
    .allowsHitTesting(!isPaused)
    .accessibilityHidden(isPaused)
  }

  @ViewBuilder
  private var controls: some View {
    switch view.options {
    case .nothing, .bet:
      if isBeforeOwnBet { numbers }
    case .chooseTrump(let trumps):
      HStack(alignment: .top, spacing: 8) {
        ForEach(trumps, id: \.self) { trump in
          suitButton(trump) { onSend(.chooseTrump(trump)) }
        }
      }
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
    case .pass, .exchange:
      confirmButton
    case .deal, .play:
      EmptyView()
    }
  }

  /// The numbers to bet, faded until it is the own turn.
  private var numbers: some View {
    let handSize = view.round?.handSize ?? 0
    let bets = view.options.bets
    return NumberRows(
      maximum: handSize,
      forbidden: bets.flatMap { bets in (0...handSize).first { !bets.contains($0) } }
    ) { onSend(.bet($0)) }
      .opacity(bets == nil ? 0.35 : 1)
      .allowsHitTesting(bets != nil)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text(verbatim: TableTexts.prompt(for: view) ?? ""))
      .accessibilityHidden(bets == nil)
  }

  private var confirmButton: some View {
    let action = selection.action(for: view.options)
    return Button(TableTexts.confirmTitle(for: view.options)) {
      if let action { onSend(action) }
    }
    .buttonStyle(.wizardPrimary)
    .disabled(action == nil)
    // Nothing to press before there is something to send.
    .opacity(action == nil ? 0 : 1)
  }

  private func suitButton(_ trump: Trump, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 6) {
        SuitMark(trump: trump, size: 48)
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
