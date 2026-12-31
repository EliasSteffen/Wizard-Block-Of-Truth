import SwiftUI
import WizardCardPlay
import WizardDomain

/// What just happened and what the player does next. Only offers what `SeatView.options` allows.
struct TableActionPanel: View {
  let view: SeatView
  /// The last card, or who got the trick.
  let news: String?
  /// `news` is about a finished trick.
  let isResult: Bool
  /// The screen still shows what happened before.
  let isPaused: Bool
  @Binding var selection: TableSelection
  let isEnabled: Bool
  /// The host may deal for a dealer who doesn't.
  let onDealForDealer: (() -> Void)?
  let onSend: (SeatAction) -> Void

  @Environment(\.locale) private var locale

  private var isWaiting: Bool { view.options == .nothing }
  private var handSize: Int { view.round?.handSize ?? 0 }

  private var isBidding: Bool { view.stage.isBidding && !isPaused }

  /// While cards are played the panel is always as high as on the own turn, so that the hand stays where it is.
  private var keepsHeight: Bool {
    switch view.stage {
    case .playing, .declaring, .changingBet, .passing, .exchanging:
      return true
    case .notStarted, .readyToDeal, .choosingTrump, .bidding, .finished:
      return isPaused
    }
  }

  var body: some View {
    ZStack {
      if keepsHeight {
        VStack(spacing: 10) {
          twoLines
          Button {} label: { Text(verbatim: " ") }
            .buttonStyle(.wizardPrimary)
        }
        .hidden()
      } else if isBidding {
        // The same while everyone bets.
        NumberRows(maximum: handSize) { _ in }
          .hidden()
      }
      VStack(spacing: 10) {
        if isPaused {
          newsLine
        } else if case .bet = view.options {
          controls
            .disabled(!isEnabled)
        } else if isWaiting {
          VStack(spacing: 4) {
            newsLine
            if let explanation {
              line(explanation, font: .footnote, color: WizardColor.muted)
            } else {
              line(TableTexts.prompt(for: view), font: .subheadline, color: WizardColor.muted)
            }
          }
          controls
            .disabled(!isEnabled)
        } else {
          ZStack {
            if keepsHeight { twoLines.hidden() }
            if let explanation {
              line(explanation, font: .footnote, color: WizardColor.muted)
            } else {
              line(TableTexts.prompt(for: view), font: .headline, color: WizardColor.text)
            }
          }
          controls
            .disabled(!isEnabled)
        }
      }
    }
  }

  private var twoLines: some View {
    Text(verbatim: "\n").font(.footnote)
  }

  @ViewBuilder
  private var newsLine: some View {
    if let news {
      line(news, font: .headline, color: isResult ? WizardColor.amber : WizardColor.text)
    }
  }

  @ViewBuilder
  private func line(_ text: String, font: Font, color: Color) -> some View {
    if !text.isEmpty {
      Text(verbatim: text)
        .font(font)
        .foregroundStyle(color)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
  }

  /// What the picked card does, unless it is just a number. The Witch's two picks need their prompt all the time.
  private var explanation: String? {
    if case .exchange = view.options { return nil }
    return selection.handCard.flatMap { $0.number == nil ? TableTexts.explanation(of: $0) : nil }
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
      NumberRows(maximum: handSize, forbidden: (0...handSize).first { !bets.contains($0) }) { onSend(.bet($0)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: TableTexts.prompt(for: view)))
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
