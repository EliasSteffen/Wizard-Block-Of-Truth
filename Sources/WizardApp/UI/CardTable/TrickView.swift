import SwiftUI
import WizardCardPlay
import WizardDomain

/// The cards in the middle. Everyone's card lies in front of them: the others' below their seats, the own one above the
/// hand. A card comes flying from its player, and all of them go to whoever wins the trick.
struct TrickView: View {
  let scene: TrickPresenter.Scene
  /// In the order of their seats on the screen.
  let others: [Player]
  let own: Player?
  /// Whose card comes next.
  let nextSeat: UUID?
  /// Cards the Witch may take.
  let choices: [PlayingCard]
  let maxCardWidth: CGFloat
  /// Middle of the others' avatars.
  let seatCenters: [UUID: CGPoint]
  @Binding var selection: PlayingCard?
  let onExplain: (PlayingCard) -> Void

  @State private var width: CGFloat = 343
  /// Middle of each place for a card.
  @State private var centers: [UUID: CGPoint] = [:]
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var winner: UUID? { scene.result?.winner }

  private var cardWidth: CGFloat {
    let count = CGFloat(max(1, others.count))
    return min(maxCardWidth, ((width - TableSeatsView.spacing * (count - 1)) / count).rounded(.down))
  }

  var body: some View {
    VStack(spacing: 0) {
      // Measures the room there is, not the cards: their size depends on it.
      Color.clear
        .frame(height: 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      VStack(spacing: 8) {
        HStack(alignment: .top, spacing: TableSeatsView.spacing) {
          ForEach(others, id: \.id) { player in
            place(of: player)
              .frame(maxWidth: .infinity)
          }
        }
        if let own {
          place(of: own)
        }
      }
    }
    .animation(.smooth(duration: 0.5), value: scene)
  }

  private func place(of player: Player) -> some View {
    let play = scene.trick.plays.first { $0.seat == player.id }
    let isNext = nextSeat == player.id
    return VStack(spacing: 2) {
      ZStack {
        RoundedRectangle(cornerRadius: cardWidth * 0.14, style: .continuous)
          .strokeBorder(
            isNext ? WizardColor.accent : WizardColor.line,
            style: StrokeStyle(lineWidth: isNext ? 2 : 1, dash: [5, 4])
          )
          .accessibilityHidden(true)
        if let play {
          card(play, of: player)
            .id(play.card)
            .transition(flight(from: player.id))
        }
      }
      .frame(width: cardWidth, height: cardWidth * CardFaceView.heightRatio)
      .onTableCenterChange { centers[player.id] = $0 }
      if dynamicTypeSize.isAccessibilitySize {
        // The seats are in a grid then, not above their cards.
        Text(verbatim: player.name)
          .font(.caption)
          .foregroundStyle(WizardColor.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .accessibilityHidden(true)
      }
    }
  }

  private func card(_ play: PlayedCard, of player: Player) -> some View {
    let isChoice = choices.contains(play.card)
    let isSelected = selection == play.card
    let isLoser = winner != nil && winner != player.id && choices.isEmpty
    return PlayedCardView(play: play, width: cardWidth)
      .overlay {
        if isSelected || winner == player.id {
          RoundedRectangle(cornerRadius: cardWidth * 0.14, style: .continuous)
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

  // MARK: - Ways

  private func flight(from seat: UUID) -> CardFlight {
    guard !reduceMotion else { return CardFlight(start: .zero, end: .zero, scale: 1) }
    return CardFlight(
      start: way(from: seat, to: seat),
      end: winner.map { way(from: seat, to: $0) } ?? .zero,
      scale: 0.4
    )
  }

  /// From the place of `seat`'s card to a player.
  private func way(from seat: UUID, to player: UUID) -> CGSize {
    guard let place = centers[seat] else { return .zero }
    let target: CGPoint
    if player == own?.id {
      // The hand is below the table.
      guard let ownPlace = centers[player] else { return .zero }
      target = CGPoint(x: ownPlace.x, y: ownPlace.y + 170)
    } else {
      guard let center = seatCenters[player] else { return .zero }
      target = center
    }
    return CGSize(width: target.x - place.x, height: target.y - place.y)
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
