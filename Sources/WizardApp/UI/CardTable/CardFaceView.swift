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

/// The front of a card. Its upper left corner says what it is, so it can be read in a fanned hand.
struct CardFaceView: View {
  static let heightRatio: CGFloat = 1.45

  let card: PlayingCard
  let width: CGFloat

  var body: some View {
    Group {
      if let number = card.number {
        numberFace(number.suit, number.value)
      } else {
        pictureFace
      }
    }
    .frame(width: width, height: width * Self.heightRatio)
    .clipShape(outline)
    .overlay { outline.strokeBorder(WizardColor.line, lineWidth: 1) }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: TableTexts.name(of: card)))
  }

  private var outline: RoundedRectangle {
    RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
  }

  private func numberFace(_ suit: Suit, _ value: Int) -> some View {
    ZStack {
      suit.color
      VStack(spacing: 0) {
        Text(verbatim: "\(value)")
          .font(WizardFont.fixedDisplay(width * 0.5))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .frame(width: width * 0.48, height: width * 0.46)
        Image(systemName: suit.symbolName)
          .font(.system(size: width * 0.2))
      }
      .padding(width * 0.05)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      Image(systemName: suit.symbolName)
        .font(.system(size: width * 0.5))
        .opacity(0.3)
        .padding(width * 0.08)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
    .foregroundStyle(WizardColor.avatarInk)
  }

  private var pictureFace: some View {
    ZStack {
      WizardColor.raised
      picture(size: width * 0.42)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(width * 0.03)
      picture(size: width * 0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(width * 0.04)
    }
  }

  private func picture(size: CGFloat) -> some View {
    Image(assetName)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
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
    ForEach([PlayingCard.number(.red, 13), .number(.blue, 7), .wizard(.red), .jester(.blue), .special(.dragon)], id: \.self) {
      CardFaceView(card: $0, width: 62)
    }
  }
  .padding()
  .wizardBackground()
}
