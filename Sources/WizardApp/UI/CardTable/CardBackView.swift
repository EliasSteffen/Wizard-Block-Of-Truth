import SwiftUI

/// The back of a card, the same for all.
struct CardBackView: View {
  let width: CGFloat

  var body: some View {
    let outline = RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
    outline
      .fill(WizardColor.cardBack)
      .overlay { outline.strokeBorder(WizardColor.cardBackLine, lineWidth: width < 30 ? 1 : 1.5) }
      .overlay {
        HexagonShape()
          .fill(WizardColor.cardBackMark)
          .frame(width: width * 0.42, height: width * 0.47)
      }
      .frame(width: width, height: width * TableRing.cardRatio)
      .accessibilityHidden(true)
  }
}

/// The deck in the middle of the table. While it is shuffled, two halves slide into each other again and again.
struct DeckView: View {
  private static let cardCount = 8
  static let width: CGFloat = 48

  let isShuffling: Bool

  @State private var isSplit = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      ForEach(0..<Self.cardCount, id: \.self) { index in
        let side: CGFloat = isSplit ? (index.isMultiple(of: 2) ? -1 : 1) : 0
        CardBackView(width: Self.width)
          .rotationEffect(.degrees(side * 9))
          .lyingOnTheTable()
          .offset(x: side * Self.width * 0.6, y: -CGFloat(index) * 1.2)
          .animation(.snappy(duration: 0.26).delay(Double(index) * 0.012), value: isSplit)
      }
    }
    .accessibilityHidden(true)
    .task(id: isShuffling) {
      guard isShuffling, !reduceMotion else {
        isSplit = false
        return
      }
      // Two times apart and together, that is as long as `TrickPresenter` shuffles.
      for _ in 0..<4 {
        isSplit.toggle()
        guard (try? await Task.sleep(for: TrickPresenter.Beat.shuffling.duration / 4)) != nil else { return }
      }
    }
  }
}

#Preview("Deck") {
  HStack(spacing: 60) {
    DeckView(isShuffling: true)
    CardBackView(width: 18)
  }
  .padding(80)
  .wizardBackground()
}
