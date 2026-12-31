import SwiftUI
import WizardCardPlay

/// The player's own cards as a fan, up to twenty in two rows. The first tap raises a card, a second tap, dragging it up or
/// the button next to it plays it. A card that can't be picked right now explains itself instead.
struct HandView: View {
  let cards: [PlayingCard]
  /// So many of them have been dealt.
  let dealtCount: Int
  /// Cards to pick from; the others are dimmed. `nil`: nothing to pick, all look normal.
  let choices: [PlayingCard]?
  /// The raised card may be played now.
  let canPlay: Bool
  let cardWidth: CGFloat
  /// Where the deck is on the screen.
  let deck: CGPoint
  @Binding var selection: PlayingCard?
  /// Where each card is on the screen. Keeps those that were played, because they start from there.
  @Binding var centers: [PlayingCard: CGPoint]
  let onPlay: (PlayingCard) -> Void
  let onExplain: (PlayingCard) -> Void

  private static let maximumPerRow = 10

  @State private var center = CGPoint.zero
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var rows: [[PlayingCard]] {
    guard cards.count > Self.maximumPerRow else { return [cards] }
    let half = (cards.count + 1) / 2
    return [Array(cards.prefix(half)), Array(cards.dropFirst(half))]
  }

  static func cardWidth(for count: Int, isCompact: Bool) -> CGFloat { isCompact || count > 5 ? 62 : 74 }

  var body: some View {
    let dealt = Set(cards.prefix(dealtCount))
    ZStack {
      if dealt.count < cards.count {
        // As high as with all cards from the start.
        fans { _ in true }
          .hidden()
      }
      fans { dealt.contains($0) }
    }
    .frame(maxWidth: 620)
    .frame(maxWidth: .infinity)
    // Room for the raised card.
    .padding(.top, HandCard.lift)
    .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(TableSpace.name)).center } action: { center = $0 }
    .overlay(alignment: .top) {
      if let selection, cards.contains(selection) {
        // In the free corners between the own place and the others, so that it takes no space.
        controls(for: selection)
          .alignmentGuide(.top) { $0[.bottom] + 4 }
          .transition(.opacity)
      }
    }
    .animation(.snappy, value: selection)
    .animation(.smooth(duration: 0.35), value: dealtCount)
    .animation(.snappy, value: cards)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("UI.CardTable.Hand"))
  }

  /// Explains and plays the raised card.
  private func controls(for card: PlayingCard) -> some View {
    HStack {
      Button {
        onExplain(card)
      } label: {
        Label("UI.CardTable.Guide.Title", systemImage: "questionmark")
          .labelStyle(.iconOnly)
          .frame(width: 36, height: 36)
          .foregroundStyle(WizardColor.text)
          .background(WizardColor.raised, in: Circle())
      }
      Spacer(minLength: 0)
      if canPlay {
        Button {
          onPlay(card)
        } label: {
          Text("UI.CardTable.Play")
            .padding(.horizontal, 16)
            .frame(height: 36)
            .foregroundStyle(WizardColor.onAccent)
            .background(WizardColor.accent, in: Capsule())
        }
      }
    }
    .font(.subheadline.weight(.bold))
    .buttonStyle(.plain)
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  private func fans(where isShown: @escaping (PlayingCard) -> Bool) -> some View {
    let fan = FanLayout()
    let rows = rows
    // The front row leaves the upper corners of the back row in sight.
    return VStack(spacing: -cardWidth * 1.25) {
      ForEach(rows.indices, id: \.self) { index in
        let row = rows[index].filter(isShown)
        fan {
          ForEach(Array(row.enumerated()), id: \.element) { position, card in
            HandCard(
              card: card,
              width: cardWidth,
              lean: fan.angle(of: position, in: row.count),
              isChoice: choices?.contains(card) ?? false,
              isDimmed: choices.map { !$0.contains(card) } ?? false,
              isSelected: selection == card,
              onTap: { tap(card) },
              onDragOut: { onPlay(card) }
            )
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(TableSpace.name)).center } action: {
              centers[card] = $0
            }
            .transition(.asymmetric(insertion: arrival, removal: .identity))
          }
        }
      }
    }
  }

  /// New cards come from the deck.
  private var arrival: AnyTransition {
    guard !reduceMotion else { return .opacity }
    let way = CGSize(width: deck.x - center.x, height: deck.y - center.y)
    return AnyTransition(CardFlight(start: CardPose(offset: way, scale: DeckView.width / cardWidth)))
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
  let lean: Angle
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
      .rotationEffect(lean)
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

/// Cards held like in a hand, see `CardFan`. The layout only puts them in their places; turn each one by `angle(of:in:)`.
struct FanLayout: Layout {
  /// Between two neighbours, in degrees.
  var lean: Double = 6
  /// At most between the first and the last card.
  var spread: Double = 30

  func angle(of index: Int, in count: Int) -> Angle {
    .radians(CardFan.angle(of: index, in: count, lean: lean, spread: spread))
  }

  private func fan(_ subviews: Subviews, maxWidth: CGFloat?) -> CardFan {
    CardFan(
      count: subviews.count,
      card: subviews.first?.sizeThatFits(.unspecified) ?? .zero,
      maxWidth: maxWidth ?? .infinity,
      lean: lean,
      spread: spread
    )
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    fan(subviews, maxWidth: proposal.width).size
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let centers = fan(subviews, maxWidth: proposal.width).centers
    for (subview, center) in zip(subviews, centers) {
      subview.place(
        at: CGPoint(x: bounds.minX + center.x, y: bounds.minY + center.y), anchor: .center, proposal: .unspecified
      )
    }
  }
}

/// The table screen between its bars, for cards that fly across it.
enum TableSpace {
  static let name = "cardTable"
}

extension CGRect {
  fileprivate var center: CGPoint { CGPoint(x: midX, y: midY) }
}

#Preview("Hands") {
  @Previewable @State var selection: PlayingCard?
  let deck = Deck.cards(with: [.dragon, .cloud])
  ScrollView {
    VStack(spacing: 30) {
      ForEach([1, 5, 10, 20], id: \.self) { count in
        HandView(
          cards: Array(deck.suffix(count)),
          dealtCount: count,
          choices: Array(deck.suffix(count / 2 + 1)),
          canPlay: true,
          cardWidth: HandView.cardWidth(for: count, isCompact: false),
          deck: .zero,
          selection: $selection,
          centers: .constant([:]),
          onPlay: { _ in },
          onExplain: { _ in }
        )
      }
    }
    .padding()
  }
  .wizardBackground()
}
