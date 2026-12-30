import SwiftUI
import WizardCardPlay
import WizardDomain

/// The cards in the middle: what has been played, and a place for everyone who still has to.
struct TrickView: View {
  let trick: Trick
  let players: [Player]
  /// Set once the trick is over.
  var winner: UUID?
  /// Cards the Witch may take.
  var choices: [PlayingCard] = []
  var maxCardWidth: CGFloat = 76
  @Binding var selection: PlayingCard?

  @State private var width: CGFloat = 343
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let spacing: CGFloat = 6

  /// Everyone in the order they play.
  private var order: [Player] {
    guard let first = players.firstIndex(where: { $0.id == trick.leader }) else { return players }
    return Array(players[first...] + players[..<first])
  }

  private var cardWidth: CGFloat {
    let count = CGFloat(max(1, players.count))
    return min(maxCardWidth, ((width - Self.spacing * (count - 1)) / count).rounded(.down))
  }

  var body: some View {
    VStack(spacing: 0) {
      // Measures the room there is, not the cards: their size depends on it.
      Color.clear
        .frame(height: 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      HStack(alignment: .top, spacing: Self.spacing) {
        ForEach(order, id: \.id) { player in
          place(of: player)
        }
      }
    }
    .animation(.snappy, value: trick)
  }

  @ViewBuilder
  private func place(of player: Player) -> some View {
    let play = trick.plays.first { $0.seat == player.id }
    let isNext = winner == nil && order.indices.contains(trick.plays.count) && order[trick.plays.count].id == player.id
    VStack(spacing: 6) {
      ZStack {
        RoundedRectangle(cornerRadius: cardWidth * 0.14, style: .continuous)
          .strokeBorder(
            isNext ? WizardColor.accent : WizardColor.line,
            style: StrokeStyle(lineWidth: isNext ? 2 : 1, dash: [5, 4])
          )
        if let play {
          card(play)
            .transition(reduceMotion ? .opacity : .scale(scale: 1.4).combined(with: .opacity))
        }
      }
      .frame(width: cardWidth, height: cardWidth * CardFaceView.heightRatio)
      Text(verbatim: player.name)
        .font(.caption.weight(isNext || winner == player.id ? .bold : .regular))
        .foregroundStyle(winner == player.id ? WizardColor.amber : isNext ? WizardColor.accent : WizardColor.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: cardWidth)
    }
    .accessibilityElement(children: choices.isEmpty ? .combine : .contain)
  }

  @ViewBuilder
  private func card(_ play: PlayedCard) -> some View {
    let isChoice = choices.contains(play.card)
    let isMarked = winner == play.seat || selection == play.card
    PlayedCardView(play: play, width: cardWidth)
      .overlay {
        if isMarked {
          RoundedRectangle(cornerRadius: cardWidth * 0.14, style: .continuous)
            .strokeBorder(selection == play.card ? WizardColor.accent : WizardColor.amber, lineWidth: 3)
        }
      }
      .onTapGesture {
        if isChoice { selection = play.card }
      }
      .accessibilityAddTraits(isChoice ? .isButton : [])
      .accessibilityAddTraits(selection == play.card ? .isSelected : [])
      .accessibilityAction { if isChoice { selection = play.card } }
  }
}
