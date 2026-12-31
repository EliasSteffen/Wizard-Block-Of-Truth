import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Everyone around the table with their cards in the hand, the own seat at the bottom. Play goes clockwise. In the
/// middle the deck is shuffled and dealt; the cards of a trick are drawn above it by `TrickView`.
struct TableRingView: View {
  static let cardWidthInHand: CGFloat = 20

  let snapshot: TableSnapshot
  /// Beginning with the own seat, in the order they play.
  let players: [Player]
  /// The deck is still in the middle.
  let dealing: TrickPresenter.Dealing?
  /// Cards are being played.
  let hasTrick: Bool
  let heldCards: [UUID: Int]
  let wonTricks: [UUID: Int]
  /// Whose turn it is, once this screen has shown everything before.
  let waitingFor: [UUID]
  /// Leads the next trick, as soon as this screen has got there.
  let beginner: UUID?
  let isCompact: Bool
  let onTapPlayer: (UUID) -> Void
  let onExplain: (PlayingCard) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The turned-up card of the round lies in the middle until cards are played there or held up ("Foresight").
  static func showsTurnedUp(in view: SeatView, hasTrick: Bool) -> Bool {
    !hasTrick && view.stage.isDealt && view.turnedUp != nil && !view.seats.values.contains { !$0.openCards.isEmpty }
  }

  private var view: SeatView { snapshot.view }

  var body: some View {
    GeometryReader { proxy in
      let ring = TableRing(size: proxy.size, count: players.count, isCompact: isCompact)
      ZStack {
        surface(ring)
        centerpiece
          .position(ring.center)
        ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
          if index > 0 {
            hand(of: player, index: index, in: ring)
          }
        }
        ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
          seat(player)
            .frame(width: ring.seatSize.width, height: ring.seatSize.height)
            .position(ring.seats[index])
        }
      }
    }
    // The places have a fixed size; explanations and messages around the table grow with the text size.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  /// The table, tilted away: frame, top, front edge and shadow.
  private func surface(_ ring: TableRing) -> some View {
    let table = Self.outline(ring.tableCorners(), radius: 10)
    let top = Self.outline(ring.tableCorners(inset: TableRing.frameWidth), radius: 6)
    return ZStack {
      table.fill(.black.opacity(0.6)).offset(y: 24).blur(radius: 10)
      table.fill(WizardColor.tableEdge).offset(y: 13)
      table.fill(LinearGradient(colors: WizardColor.tableFrame, startPoint: .top, endPoint: .bottom))
      top.fill(LinearGradient(colors: WizardColor.tableTop, startPoint: .top, endPoint: .bottom))
      top.stroke(WizardColor.tableEdge, lineWidth: 1.5)
    }
    .accessibilityHidden(true)
  }

  private static func outline(_ corners: [CGPoint], radius: CGFloat) -> Path {
    Path { path in
      guard let first = corners.first, let last = corners.last else { return }
      path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
      for (corner, next) in zip(corners, corners.dropFirst() + [first]) {
        path.addArc(tangent1End: corner, tangent2End: next, radius: radius)
      }
      path.closeSubpath()
    }
  }

  @ViewBuilder
  private var centerpiece: some View {
    if let dealing {
      DeckView(isShuffling: dealing.packets == nil)
    } else if let card = view.turnedUp, Self.showsTurnedUp(in: view, hasTrick: hasTrick) {
      CardFaceView(card: card, width: 58)
        .overlay(alignment: .topTrailing) {
          // The card doesn't say which trump somebody picked.
          if view.trumpChooser != nil, let trump = view.trump {
            SuitMark(trump: trump, size: 40)
              .offset(x: 18, y: -12)
              .transition(.scale(scale: 2.4).combined(with: .opacity))
          }
        }
        .animation(.bouncy, value: view.trump)
        .rotationEffect(.degrees(-4))
        .lyingOnTheTable()
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .onTapGesture { onExplain(card) }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onExplain(card) }
    } else if !hasTrick, case .readyToDeal = view.stage {
      DeckView(isShuffling: false)
    }
  }

  private func seat(_ player: Player) -> some View {
    Button {
      onTapPlayer(player.id)
    } label: {
      SeatTile(
        player: player,
        view: view,
        presence: player.id == view.seat ? nil : snapshot.presence[player.id],
        wonTricks: wonTricks[player.id] ?? 0,
        isTurn: waitingFor.contains(player.id),
        begins: beginner == player.id,
        isCompact: isCompact
      )
    }
    .buttonStyle(.plain)
  }

  /// Only backs, except for the one card on the forehead in a "Foresight" round.
  @ViewBuilder
  private func hand(of player: Player, index: Int, in ring: TableRing) -> some View {
    let held = heldCards[player.id] ?? 0
    let place = ring.hand(ofSeat: index)
    if let open = view.seats[player.id]?.openCards.first {
      if held > 0 {
        CardFaceView(card: open, width: ring.cardWidth)
          .onTapGesture { onExplain(open) }
          .accessibilityLabel(
            Text(verbatim: "\(TableTexts.label(of: player, in: view)): \(TableTexts.name(of: open))")
          )
          .rotationEffect(.degrees(ring.cards[index].tilt))
          .lyingOnTheTable()
          .scaleEffect(ring.cards[index].scale)
          .offset(ring.cards[index].offset)
          .position(ring.center)
      }
    } else {
      let fan = FanLayout(lean: 13, spread: 84)
      let way = CGSize(width: ring.center.x - place.x, height: ring.center.y - place.y)
      fan {
        ForEach(0..<held, id: \.self) { card in
          CardBackView(width: Self.cardWidthInHand)
            .rotationEffect(fan.angle(of: card, in: held))
            .transition(
              .asymmetric(
                insertion: reduceMotion
                  ? AnyTransition.opacity
                  : AnyTransition(
                    CardFlight(start: CardPose(offset: way, scale: DeckView.width / Self.cardWidthInHand))
                  ),
                removal: .opacity
              )
            )
        }
      }
      .frame(width: ring.seatSize.width - 8)
      .animation(.smooth(duration: 0.35), value: held)
      .position(place)
      .accessibilityHidden(true)
    }
  }
}
