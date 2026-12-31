import SwiftUI
import WizardCardPlay

/// The player's own cards, up to twenty in two fanned rows. The first tap raises a card, a second tap or dragging it
/// up plays it. A card that can't be picked right now explains itself instead.
struct HandView: View {
  let cards: [PlayingCard]
  /// Cards to pick from; the others are dimmed. `nil`: nothing to pick, all look normal.
  let choices: [PlayingCard]?
  @Binding var selection: PlayingCard?
  let onPlay: (PlayingCard) -> Void
  let onExplain: (PlayingCard) -> Void

  private static let maximumPerRow = 10

  private var rows: [[PlayingCard]] {
    guard cards.count > Self.maximumPerRow else { return [cards] }
    let half = (cards.count + 1) / 2
    return [Array(cards.prefix(half)), Array(cards.dropFirst(half))]
  }

  private var cardWidth: CGFloat { cards.count > 5 ? 62 : 74 }

  var body: some View {
    let rows = rows
    VStack(spacing: rows.count > 1 ? -cardWidth * 0.5 : 0) {
      ForEach(rows.indices, id: \.self) { index in
        FanLayout(spacing: 6) {
          ForEach(rows[index], id: \.self) { card in
            HandCard(
              card: card,
              width: cardWidth,
              isChoice: choices?.contains(card) ?? false,
              isDimmed: choices.map { !$0.contains(card) } ?? false,
              isSelected: selection == card,
              onTap: { tap(card) },
              onDragOut: { onPlay(card) }
            )
          }
        }
      }
    }
    .frame(maxWidth: 620)
    .frame(maxWidth: .infinity)
    // Room for the raised card.
    .padding(.top, HandCard.lift)
    .animation(.snappy, value: cards)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("UI.CardTable.Hand"))
  }

  private func tap(_ card: PlayingCard) {
    if choices?.contains(card) != true {
      onExplain(card)
    } else if selection == card {
      onPlay(card)
    } else {
      selection = card
    }
  }
}

private struct HandCard: View {
  static let lift: CGFloat = 16
  private static let dragDistance: CGFloat = 70

  let card: PlayingCard
  let width: CGFloat
  let isChoice: Bool
  let isDimmed: Bool
  let isSelected: Bool
  let onTap: () -> Void
  let onDragOut: () -> Void

  @GestureState private var drag = CGSize.zero

  var body: some View {
    CardFaceView(card: card, width: width)
      .overlay {
        if isDimmed {
          RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
            .fill(WizardColor.background.opacity(0.6))
        }
      }
      .overlay {
        if isSelected {
          RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
            .strokeBorder(WizardColor.accent, lineWidth: 3)
        }
      }
      .offset(y: isSelected ? -Self.lift : 0)
      .offset(drag)
      .animation(.snappy(duration: 0.2), value: isSelected)
      .animation(.snappy(duration: 0.2), value: drag)
      .contentShape(Rectangle())
      .onTapGesture(perform: onTap)
      .gesture(dragOut, isEnabled: isChoice)
      .zIndex(drag == .zero ? 0 : 1)
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
      .accessibilityHint(isDimmed ? Text("UI.CardTable.Card.NotAllowed") : Text(verbatim: ""))
      .accessibilityAction(.default, onTap)
  }

  private var dragOut: some Gesture {
    DragGesture(minimumDistance: 12)
      .updating($drag) { value, state, _ in state = value.translation }
      .onEnded { value in
        if value.translation.height < -Self.dragDistance { onDragOut() }
      }
  }
}

/// Cards side by side; they overlap when there is not enough room.
struct FanLayout: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
    return CGSize(width: min(natural, proposal.width ?? natural), height: sizes.map(\.height).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let last = subviews.last?.sizeThatFits(.unspecified) else { return }
    let step = subviews.count > 1
      ? min(last.width + spacing, (bounds.width - last.width) / CGFloat(subviews.count - 1))
      : 0
    for (index, subview) in subviews.enumerated() {
      subview.place(at: CGPoint(x: bounds.minX + step * CGFloat(index), y: bounds.minY), proposal: .unspecified)
    }
  }
}

#Preview("Hands") {
  @Previewable @State var selection: PlayingCard?
  let deck = Deck.cards(with: [.dragon, .cloud])
  ScrollView {
    VStack(spacing: 30) {
      ForEach([1, 5, 10, 20], id: \.self) { count in
        HandView(
          cards: Array(deck.suffix(count)),
          choices: Array(deck.suffix(count / 2 + 1)),
          selection: $selection,
          onPlay: { _ in },
          onExplain: { _ in }
        )
      }
    }
    .padding()
  }
  .wizardBackground()
}
