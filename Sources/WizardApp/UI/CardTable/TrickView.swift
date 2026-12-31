import SwiftUI
import WizardCardPlay
import WizardDomain

/// The cards of the trick. Each comes flying out of its player's hand; when the trick is over they are pushed together,
/// turned over and go to the tricks of whoever wins it. Lies above the whole screen, because the own cards start below
/// the table.
struct TrickView: View {
  /// Without one the view stays, or the first card would appear without its flight.
  let scene: TrickPresenter.Scene?
  let view: SeatView
  /// Beginning with the own seat, in the order they play.
  let players: [Player]
  /// Of the table on the screen.
  let tableFrame: CGRect
  /// Where the own cards are on the screen or were before they were played.
  let handCenters: [PlayingCard: CGPoint]
  let handCardWidth: CGFloat
  /// Cards the Witch may take.
  let choices: [PlayingCard]
  let isCompact: Bool
  @Binding var selection: PlayingCard?
  let onExplain: (PlayingCard) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var isGathered: Bool { scene?.isGathered ?? false }
  private var winner: UUID? { scene?.result?.winner }

  var body: some View {
    let ring = TableRing(size: tableFrame.size, count: players.count, isCompact: isCompact)
    ZStack {
      ForEach(scene?.trick.plays ?? [], id: \.card) { play in
        if let index = players.firstIndex(where: { $0.id == play.seat }) {
          card(play, of: players[index], index: index, in: ring)
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(flight(of: play, index: index, in: ring)))
        }
      }
    }
    .frame(width: ring.cardWidth, height: ring.cardWidth * TableRing.cardRatio)
    .position(x: tableFrame.minX + ring.center.x, y: tableFrame.minY + ring.center.y)
    .animation(.smooth(duration: 0.45), value: scene)
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  private func card(_ play: PlayedCard, of player: Player, index: Int, in ring: TableRing) -> some View {
    let isSelected = selection == play.card
    let isMarked = isSelected || (winner == player.id && !isGathered)
    let place = ring.cards[index]
    return PlayedCardView(play: play, width: ring.cardWidth)
      .overlay {
        if isMarked {
          RoundedRectangle(cornerRadius: ring.cardWidth * 0.14, style: .continuous)
            .strokeBorder(isSelected ? WizardColor.accent : WizardColor.amber, lineWidth: 3)
        }
      }
      .modifier(CardFlip(degrees: isGathered ? 180 : 0, width: ring.cardWidth))
      .shadow(color: isMarked ? WizardColor.amber.opacity(0.8) : .black.opacity(0.35), radius: isMarked ? 9 : 3, y: 1)
      .scaleEffect(isMarked ? 1.1 : 1)
      .onTapGesture { tap(play.card) }
      .accessibilityLabel(Text(verbatim: "\(TableTexts.label(of: player, in: view)): \(TableTexts.name(of: play))"))
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction(.default) { tap(play.card) }
      .rotationEffect(.degrees(isGathered ? place.tilt / 3 : place.tilt))
      .lyingOnTheTable()
      .scaleEffect(isGathered ? 1 : place.scale)
      .offset(isGathered ? .zero : place.offset)
  }

  private func tap(_ card: PlayingCard) {
    if choices.contains(card) {
      selection = card
    } else {
      onExplain(card)
    }
  }

  /// From the hand to the table, and from the pile in the middle to the winner's tricks. Without a winner (Bomb) the pile
  /// just disappears.
  private func flight(of play: PlayedCard, index: Int, in ring: TableRing) -> CardFlight {
    func way(to point: CGPoint) -> CGSize {
      CGSize(width: point.x - ring.center.x, height: point.y - ring.center.y)
    }
    var start = CardPose(
      offset: way(to: ring.hand(ofSeat: index)), scale: TableRingView.cardWidthInHand / ring.cardWidth,
      stretch: 1 / TableRing.foreshortening
    )
    if index == 0 {
      let hand = handCenters[play.card].map { CGPoint(x: $0.x - tableFrame.minX, y: $0.y - tableFrame.minY) }
      start = CardPose(
        offset: way(to: hand ?? CGPoint(x: ring.center.x, y: tableFrame.height + 80)),
        scale: handCardWidth / ring.cardWidth,
        stretch: 1 / TableRing.foreshortening
      )
    }
    // The flight scales the card together with its distance from the center.
    let place = ring.cards[index].offset
    start.offset.width -= place.width * start.scale
    start.offset.height -= place.height * start.scale * start.stretch

    let end = players.firstIndex { $0.id == winner }.map {
      CardPose(offset: way(to: ring.wonTricks(ofSeat: $0)), scale: TableRing.wonCardWidth / ring.cardWidth)
    }
    return CardFlight(start: start, end: end ?? CardPose(scale: 0.8, opacity: 0))
  }
}

/// How a card looks at the far end of its flight.
struct CardPose {
  /// Seen from its place on the table.
  var offset = CGSize.zero
  var scale: CGFloat = 1
  /// Makes a card that lies on the tilted table as high again as one held in a hand.
  var stretch: CGFloat = 1
  var opacity: Double = 1
}

extension View {
  /// Tilted away like the table itself.
  func lyingOnTheTable() -> some View {
    rotation3DEffect(.degrees(TableRing.tableTilt), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
  }
}

/// A card on its way.
struct CardFlight: Transition {
  var start = CardPose()
  var end = CardPose()

  // TEMPORARY for the pictures of the render test.
  static var properties: TransitionProperties { TransitionProperties(hasMotion: false) }

  func body(content: Content, phase: TransitionPhase) -> some View {
    let pose = pose(in: phase)
    content
      .scaleEffect(x: pose.scale, y: pose.scale * pose.stretch)
      .opacity(pose.opacity)
      .offset(pose.offset)
  }

  private func pose(in phase: TransitionPhase) -> CardPose {
    switch phase {
    case .willAppear:
      return start
    case .identity:
      return CardPose()
    case .didDisappear:
      return end
    }
  }
}

/// Turns a card over; from 90 degrees on its back shows.
private struct CardFlip: ViewModifier, Animatable {
  var degrees: Double
  let width: CGFloat

  nonisolated var animatableData: Double {
    get { degrees }
    set { degrees = newValue }
  }

  func body(content: Content) -> some View {
    content
      .overlay {
        if degrees > 90 {
          CardBackView(width: width)
        }
      }
      .rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
  }
}
