import SwiftUI
import WizardDomain
#if canImport(UIKit)
import UIKit
#endif

/// The people at the table. Tap a seat for its actions; touch and hold it to drag it to another place.
struct SeatTableView: View {
  enum Purpose {
    case newGame
    /// Several phones: the dealer is picked in the lobby.
    case newMultiPhoneGame
    /// A game that is being played: nobody comes or goes, and the dealer is the one of the open round.
    case runningGame
  }

  @Binding var table: TableDraft
  let purpose: Purpose

  /// The seat that follows the finger. Its place in the grid stays empty until it lands.
  private struct Drag: Equatable {
    let seatID: UUID
    let start: CGPoint
    /// From the finger to the middle of the seat, so the seat does not jump when it is picked up.
    let grabOffset: CGSize
    var center: CGPoint
    var hasMoved = false
    var isLanding = false
  }

  private static let badgeSize: CGFloat = 56
  /// A finger is never quite still; less than this still counts as a tap that took a little longer.
  private static let tapTolerance: CGFloat = 10

  @State private var gridSize = CGSize.zero
  @State private var drag: Drag?
  @State private var selectedSeatID: UUID?

  private var layout: SeatGridLayout {
    SeatGridLayout(seatCount: table.seats.count, size: gridSize)
  }

  var body: some View {
    LazyVGrid(
      columns: Array(
        repeating: GridItem(.flexible(), spacing: SeatGridLayout.columnSpacing),
        count: layout.columns
      ),
      spacing: SeatGridLayout.rowSpacing
    ) {
      ForEach(Array(table.seats.enumerated()), id: \.element.id) { index, seat in
        seatView(seat, number: index + 1)
      }
    }
    .animation(.snappy, value: table)
    .onGeometryChange(for: CGSize.self) { $0.size } action: { gridSize = $0 }
    .overlay(alignment: .topLeading) { floatingSeat }
    .contentShape(Rectangle())
#if canImport(UIKit)
    .gesture(HoldAndDragGesture(onEvent: handle))
#endif
    .sensoryFeedback(.impact, trigger: drag?.seatID) { _, picked in picked != nil }
    .sensoryFeedback(.selection, trigger: table.seats.map(\.id)) { _, _ in drag != nil }
  }

  // MARK: - Seats

  private func seatView(_ seat: Player, number: Int) -> some View {
    let isDragged = drag?.seatID == seat.id
    // Not a `Button`: it would keep the touch for itself, and the table could not be dragged.
    return seatLabel(seat, number: number)
      .opacity(isDragged ? 0 : 1)
      .background(alignment: .top) {
        if isDragged { emptyHexagon(WizardColor.line) }
      }
      .contentShape(Rectangle())
      .onTapGesture {
        // The finger that lets go of a dragged seat is not a tap.
        if drag == nil { selectedSeatID = seat.id }
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityHint("UI.NewGame.Seat.AccessibilityHint")
      .confirmationDialog(
        Text(verbatim: title(of: seat)),
        isPresented: Binding(
          get: { selectedSeatID == seat.id },
          set: { isPresented in if !isPresented, selectedSeatID == seat.id { selectedSeatID = nil } }
        ),
        titleVisibility: .visible
      ) {
        seatActions(seat)
      }
  }

  @ViewBuilder
  private func seatActions(_ seat: Player) -> some View {
    if purpose != .newMultiPhoneGame, seat.id != table.dealerID {
      Button(purpose == .runningGame ? "UI.TableOrder.Seat.Deals.Action" : "UI.NewGame.Seat.DealsFirst.Action") {
        table.setDealer(seat.id)
      }
    }
    if table.canMove(seat.id, by: -1) {
      Button("UI.NewGame.Seat.Earlier") { table.move(seat.id, by: -1) }
    }
    if table.canMove(seat.id, by: 1) {
      Button("UI.NewGame.Seat.Later") { table.move(seat.id, by: 1) }
    }
    if purpose != .runningGame, seat.id != table.ownSeatID {
      Button("UI.NewGame.Seat.Remove", role: .destructive) { table.remove(seat.id) }
    }
    Button("UI.Common.Cancel", role: .cancel) {}
  }

  private func seatLabel(_ seat: Player, number: Int) -> some View {
    let isDealer = purpose != .newMultiPhoneGame && seat.id == table.dealerID
    return VStack(spacing: 4) {
      if table.openSeatIDs.contains(seat.id) {
        emptyHexagon(WizardColor.muted)
      } else {
        PlayerBadge(player: seat, players: table.seats, size: Self.badgeSize, isDealer: isDealer)
      }
      Text(verbatim: title(of: seat))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WizardColor.text)
        .lineLimit(1)
      Text(verbatim: caption(of: seat, number: number, isDealer: isDealer))
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity)
  }

  /// "seat 2", "deals first" or "You · deals first".
  private func caption(of seat: Player, number: Int, isDealer: Bool) -> String {
    let place = isDealer ? dealerText : AppText.format("UI.NewGame.Seat.Number", fallback: "seat %lld", number)
    guard seat.id == table.ownSeatID else { return place }
    return "\(AppText.string("UI.GuestWaiting.You", fallback: "You")) · \(place)"
  }

  private var dealerText: String {
    purpose == .runningGame
      ? AppText.string("UI.TableOrder.Seat.Deals", fallback: "deals")
      : AppText.string("UI.NewGame.Seat.DealsFirst", fallback: "deals first")
  }

  private func emptyHexagon(_ color: Color) -> some View {
    HexagonShape()
      .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
      .frame(width: Self.badgeSize, height: Self.badgeSize * 1.12)
  }

  private func title(of seat: Player) -> String {
    table.openSeatIDs.contains(seat.id)
      ? AppText.string("UI.NewGame.Seat.Open", fallback: "Open seat")
      : seat.name
  }

  // MARK: - Drag and drop

  @ViewBuilder
  private var floatingSeat: some View {
    if let drag, let index = table.seats.firstIndex(where: { $0.id == drag.seatID }) {
      seatLabel(table.seats[index], number: index + 1)
        .frame(width: layout.cell.width)
        .modifier(LiftEffect(isLanding: drag.isLanding))
        .position(drag.center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private func handle(_ event: HoldAndDragEvent) {
    switch event {
    case .began(let point):
      guard table.seats.count > 1, let index = layout.index(at: point) else { return }
      let center = layout.center(of: index)
      drag = Drag(
        seatID: table.seats[index].id,
        start: point,
        grabOffset: CGSize(width: center.x - point.x, height: center.y - point.y),
        center: center
      )
    case .moved(let point):
      guard var moved = drag, !moved.isLanding else { return }
      moved.center = CGPoint(x: point.x + moved.grabOffset.width, y: point.y + moved.grabOffset.height)
      moved.hasMoved = moved.hasMoved
        || hypot(point.x - moved.start.x, point.y - moved.start.y) > Self.tapTolerance
      drag = moved
      if let target = layout.nearestIndex(to: moved.center) {
        table.move(moved.seatID, toSeatAt: target)
      }
    case .ended:
      guard let landing = drag, !landing.isLanding,
            let index = table.seats.firstIndex(where: { $0.id == landing.seatID }) else {
        drag = nil
        return
      }
      guard landing.hasMoved else {
        drag = nil
        selectedSeatID = landing.seatID
        return
      }
      withAnimation(.snappy(duration: 0.25)) {
        drag?.center = layout.center(of: index)
        drag?.isLanding = true
      } completion: {
        if drag?.isLanding == true { drag = nil }
      }
    }
  }
}

/// A picked-up seat is a little larger than the others.
private struct LiftEffect: ViewModifier {
  let isLanding: Bool

  @State private var isLifted = false

  func body(content: Content) -> some View {
    content
      .scaleEffect(isLifted && !isLanding ? 1.15 : 1)
      .onAppear {
        withAnimation(.snappy(duration: 0.2)) { isLifted = true }
      }
  }
}

private enum HoldAndDragEvent {
  case began(CGPoint)
  case moved(CGPoint)
  case ended
}

#if canImport(UIKit)
/// Touch and hold, then drag. UIKit's recognizer gives up as soon as the finger moves early, so scrolling still works
/// when it starts on a seat.
private struct HoldAndDragGesture: UIGestureRecognizerRepresentable {
  let onEvent: (HoldAndDragEvent) -> Void

  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let recognizer = UILongPressGestureRecognizer()
    recognizer.minimumPressDuration = 0.3
    return recognizer
  }

  func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
    let point = context.converter.localLocation
    switch recognizer.state {
    case .began:
      onEvent(.began(point))
    case .changed:
      onEvent(.moved(point))
    case .ended, .cancelled, .failed:
      onEvent(.ended)
    default:
      break
    }
  }
}
#endif
