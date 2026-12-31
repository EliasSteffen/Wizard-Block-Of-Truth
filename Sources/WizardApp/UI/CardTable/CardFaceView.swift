import SwiftUI
import WizardCardPlay
import WizardDomain

extension Suit {
  /// A shape as well as a color, for people who can't tell the colors apart.
  var symbolName: String {
    switch self {
    case .blue:
      return "drop.fill"
    case .red:
      return "flame.fill"
    case .green:
      return "leaf.fill"
    case .yellow:
      return "sun.max.fill"
    }
  }

  var color: Color { WizardColor.trump(trump) ?? WizardColor.raised }
}

/// The front of a card. All cards are built the same way: what it counts as in the upper left corner, so it can be read
/// in a fanned hand, and one picture in the middle. Cards without a suit also have their name on them.
struct CardFaceView: View {
  static let heightRatio: CGFloat = 1.45
  /// Below this width a name could not be read.
  private static let minimumWidthForName: CGFloat = 40

  let card: PlayingCard
  let width: CGFloat

  @Environment(\.locale) private var locale

  var body: some View {
    ZStack {
      if let number = card.number {
        number.suit.color
        Image(systemName: number.suit.symbolName)
          .font(.system(size: width * 0.5))
          .offset(y: width * 0.2)
      } else {
        WizardColor.cardPaper
        Image(assetName)
          .resizable()
          .scaledToFit()
          .frame(width: width * 0.7, height: width * 0.7)
          .offset(y: TableTexts.index(of: card) == nil ? -width * 0.04 : width * 0.08)
          // The drawings for a light background, whatever the app looks like.
          .environment(\.colorScheme, .light)
        if width >= Self.minimumWidthForName {
          name
        }
      }
      corner
    }
    .foregroundStyle(WizardColor.avatarInk)
    .frame(width: width, height: width * Self.heightRatio)
    .clipShape(outline)
    .overlay { outline.strokeBorder(WizardColor.line, lineWidth: 1) }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: TableTexts.name(of: card)))
  }

  private var outline: RoundedRectangle {
    RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
  }

  @ViewBuilder
  private var corner: some View {
    if let index = TableTexts.index(of: card) {
      Text(verbatim: index)
        .font(WizardFont.fixedDisplay(width * 0.48))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: width * 0.5, height: width * 0.46, alignment: .leading)
        .padding(.leading, width * 0.08)
        .padding(.top, width * 0.04)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private var name: some View {
    Text(verbatim: TableTexts.name(of: card))
      .font(.system(size: width * 0.17, weight: .bold))
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .padding(.horizontal, width * 0.05)
      .padding(.bottom, width * 0.07)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }

  private var assetName: String {
    switch card {
    case .wizard:
      return "card.wizard"
    case .jester:
      return "card.jester"
    case .special(let special):
      return special.assetName
    case .number:
      return ""
    }
  }
}

/// A card on the table with what its player made of it.
struct PlayedCardView: View {
  let play: PlayedCard
  let width: CGFloat

  var body: some View {
    CardFaceView(card: play.card, width: width)
      .overlay(alignment: .bottom) {
        if play.copy != nil || play.declaration != nil {
          detail
            .padding(.horizontal, 5)
            .frame(minHeight: width * 0.36)
            .frame(maxWidth: .infinity)
            .background(WizardColor.background.opacity(0.9))
            .clipShape(.rect(bottomLeadingRadius: width * 0.14, bottomTrailingRadius: width * 0.14))
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: TableTexts.name(of: play)))
  }

  private var detail: some View {
    HStack(spacing: 3) {
      if let copy = play.copy {
        if let number = copy.number {
          Image(systemName: number.suit.symbolName).foregroundStyle(number.suit.color)
          Text(verbatim: "\(number.value)")
        } else {
          Text(verbatim: TableTexts.name(of: copy))
        }
      }
      switch play.declaration {
      case .suit(let suit):
        Image(systemName: suit.symbolName).foregroundStyle(suit.color)
      case .some(let declaration):
        Text(verbatim: TableTexts.name(of: declaration))
      case nil:
        EmptyView()
      }
    }
    .font(.system(size: width * 0.2, weight: .bold))
    .foregroundStyle(WizardColor.text)
    .lineLimit(1)
    .minimumScaleFactor(0.5)
  }
}

#Preview("Cards") {
  HStack {
    ForEach([PlayingCard.number(.red, 13), .wizard(.red), .jester(.blue), .special(.dragon), .special(.cloud)], id: \.self) {
      CardFaceView(card: $0, width: 62)
    }
  }
  .padding()
  .wizardBackground()
}
