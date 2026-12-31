import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Everyone around the table, the own seat at the bottom, and the cards in front of them. Play goes clockwise. A card
/// comes flying from its player, and all cards of a trick go to whoever wins it.
struct TableRingView: View {
  let snapshot: TableSnapshot
  /// Beginning with the own seat, in the order they play.
  let players: [Player]
  /// `nil` while nobody is playing cards.
  let scene: TrickPresenter.Scene?
  /// Tricks of the round; `nil` as long as nobody has any.
  let wonTricks: [UUID: Int]?
  /// Whose turn it is, once this screen has shown everything before.
  let waitingFor: [UUID]
  /// Cards the Witch may take.
  let choices: [PlayingCard]
  let isCompact: Bool
  @Binding var selection: PlayingCard?
  let onTapPlayer: (UUID) -> Void
  let onExplain: (PlayingCard) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The turned-up card lies in the middle until cards are played there or held up ("Foresight").
  static func showsTurnedUp(in view: SeatView, scene: TrickPresenter.Scene?) -> Bool {
    scene == nil && view.turnedUp != nil && !view.seats.values.contains { !$0.openCards.isEmpty }
  }

  private var view: SeatView { snapshot.view }
  private var winner: UUID? { scene?.result?.winner }

  var body: some View {
    GeometryReader { proxy in
      let ring = TableRing(size: proxy.size, count: players.count, isCompact: isCompact)
      ZStack {
        surface(ring)
        centerpiece
          .position(ring.center)
        ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
          seat(player, isOwn: index == 0)
            .frame(width: ring.size(ofSeat: index).width, height: ring.size(ofSeat: index).height)
            .position(ring.seats[index])
        }
        // Above all seats, because the cards fly across them.
        ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
          place(of: player, index: index, in: ring)
            .frame(width: ring.cardWidth, height: ring.cardWidth * TableRing.cardRatio)
            .position(ring.cards[index])
        }
      }
      .animation(.smooth(duration: 0.5), value: scene)
    }
    .frame(maxWidth: 460)
    // The places have a fixed size; explanations and messages around the table grow with the text size.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  // MARK: - Table

  private func surface(_ ring: TableRing) -> some View {
    let edge = Path { path in
      path.addLines((0..<120).map { ring.edge(at: Double($0) / 120) })
      path.closeSubpath()
    }
    return ZStack {
      edge.fill(WizardColor.card)
      edge.stroke(WizardColor.line, lineWidth: 2)
      ForEach(players.indices, id: \.self) { index in
        let turn = (Double(index) + 0.5) / Double(players.count)
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(WizardColor.muted)
          .rotationEffect(.radians(ring.direction(at: turn)))
          .position(ring.edge(at: turn))
      }
    }
    .accessibilityHidden(true)
  }

  /// Between the seats until cards are played: the card turned up for trump, or the cards before the first deal.
  @ViewBuilder
  private var centerpiece: some View {
    if let card = view.turnedUp, Self.showsTurnedUp(in: view, scene: scene) {
      CardFaceView(card: card, width: 56)
        .onTapGesture { onExplain(card) }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onExplain(card) }
    } else if scene == nil, case .readyToDeal = view.stage {
      Illustration(name: "scene.emptyGames", width: 150, height: 97)
    }
  }

  private func seat(_ player: Player, isOwn: Bool) -> some View {
    Button {
      onTapPlayer(player.id)
    } label: {
      SeatTile(
        player: player,
        view: view,
        presence: isOwn ? nil : snapshot.presence[player.id],
        wonTricks: wonTricks?[player.id],
        isTurn: waitingFor.contains(player.id),
        isOwn: isOwn,
        isCompact: isCompact
      )
    }
    .buttonStyle(.plain)
  }

  // MARK: - Cards

  private func place(of player: Player, index: Int, in ring: TableRing) -> some View {
    let play = scene?.trick.plays.first { $0.seat == player.id }
    let isTurn = waitingFor.contains(player.id)
    return ZStack {
      if scene != nil {
        RoundedRectangle(cornerRadius: ring.cardWidth * 0.14, style: .continuous)
          .strokeBorder(
            isTurn ? WizardColor.accent : WizardColor.line,
            style: StrokeStyle(lineWidth: isTurn ? 2 : 1, dash: [5, 4])
          )
          .accessibilityHidden(true)
      }
      if let play {
        card(play, of: player, width: ring.cardWidth)
          .id(play.card)
          .transition(flight(of: index, in: ring))
      } else if let open = view.seats[player.id]?.openCards.first {
        // "Foresight": the card on this player's forehead.
        CardFaceView(card: open, width: ring.cardWidth)
          .onTapGesture { onExplain(open) }
      }
    }
  }

  private func card(_ play: PlayedCard, of player: Player, width: CGFloat) -> some View {
    let isSelected = selection == play.card
    let isLoser = winner != nil && winner != player.id && choices.isEmpty
    return PlayedCardView(play: play, width: width)
      .overlay {
        if isSelected || winner == player.id {
          RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
            .strokeBorder(isSelected ? WizardColor.accent : WizardColor.amber, lineWidth: 3)
        }
      }
      .opacity(isLoser ? 0.5 : 1)
      .onTapGesture { tap(play.card) }
      .accessibilityLabel(Text(verbatim: "\(player.name): \(TableTexts.name(of: play))"))
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction(.default) { tap(play.card) }
  }

  private func tap(_ card: PlayingCard) {
    if choices.contains(card) {
      selection = card
    } else {
      onExplain(card)
    }
  }

  private func flight(of index: Int, in ring: TableRing) -> CardFlight {
    guard !reduceMotion else { return CardFlight(start: .zero, end: .zero, scale: 1) }
    func way(to seat: Int) -> CGSize {
      let from = ring.cards[index], to = ring.seats[seat]
      return CGSize(width: to.x - from.x, height: to.y - from.y)
    }
    return CardFlight(
      start: way(to: index),
      end: players.firstIndex { $0.id == winner }.map(way) ?? .zero,
      scale: 0.4
    )
  }
}

/// A card on its way to the table or away from it.
private struct CardFlight: Transition {
  /// Where it comes from and where it goes, as seen from its place on the table.
  let start: CGSize
  let end: CGSize
  /// Size at the far end.
  let scale: CGFloat

  func body(content: Content, phase: TransitionPhase) -> some View {
    content
      .scaleEffect(phase.isIdentity ? 1 : scale)
      .opacity(phase.isIdentity ? 1 : 0)
      .offset(offset(in: phase))
  }

  private func offset(in phase: TransitionPhase) -> CGSize {
    switch phase {
    case .willAppear:
      return start
    case .identity:
      return .zero
    case .didDisappear:
      return end
    }
  }
}
