import Foundation

/// Who sits where around the table and where their cards lie. Seat 0 is the own one at the bottom, the others follow
/// clockwise in the order they play.
struct TableRing: Equatable {
  /// Height of a card in relation to its width.
  static let cardRatio: CGFloat = 1.45
  private static let gap: CGFloat = 4

  /// The same for everyone.
  let seatSize: CGSize
  let seats: [CGPoint]
  let cardWidth: CGFloat
  let cards: [CGPoint]
  let center: CGPoint

  private let radius: CGSize

  init(size: CGSize, count: Int, isCompact: Bool = false) {
    let seatSize = isCompact ? CGSize(width: 82, height: 70) : CGSize(width: 84, height: 98)
    let center = CGPoint(x: size.width / 2, y: size.height / 2)
    let radius = CGSize(
      width: max(0, (size.width - seatSize.width) / 2),
      height: max(0, (size.height - seatSize.height) / 2)
    )
    let seats = (0..<count).map { Self.edge(at: Double($0) / Double(count), center, radius) }

    // The largest cards that don't touch each other.
    var width: CGFloat = count > 4 ? 52 : count == 4 ? 58 : 72
    var cards = Self.cards(width: width, seats: seats, seatSize: seatSize, center: center)
    while width > 34, Self.touch(cards, width: width) {
      width -= 2
      cards = Self.cards(width: width, seats: seats, seatSize: seatSize, center: center)
    }
    self.seatSize = seatSize
    self.seats = seats
    self.cards = cards
    self.center = center
    self.radius = radius
    cardWidth = width
  }

  /// A point on the edge of the table. `turn` runs clockwise from 0 (the own seat) to 1.
  func edge(at turn: Double) -> CGPoint {
    Self.edge(at: turn, center, radius)
  }

  /// Which way play goes on at this point of the edge, in radians.
  func direction(at turn: Double) -> Double {
    let from = edge(at: turn - 0.005), to = edge(at: turn + 0.005)
    return atan2(to.y - from.y, to.x - from.x)
  }

  // MARK: - Geometry

  /// A circle that is a little fuller at the corners, which gives the cards inside more room.
  private static func edge(at turn: Double, _ center: CGPoint, _ radius: CGSize) -> CGPoint {
    let angle = .pi / 2 + turn * 2 * .pi
    func fuller(_ value: Double) -> Double { (value < 0 ? -1 : 1) * pow(abs(value), 0.7) }
    return CGPoint(
      x: center.x + radius.width * fuller(cos(angle)),
      y: center.y + radius.height * fuller(sin(angle))
    )
  }

  /// Each card lies on the way from its seat to the center, right in front of the seat.
  private static func cards(width: CGFloat, seats: [CGPoint], seatSize: CGSize, center: CGPoint) -> [CGPoint] {
    seats.map { seat in
      let way = CGSize(width: center.x - seat.x, height: center.y - seat.y)
      let across = ((seatSize.width + width) / 2 + gap) / max(abs(way.width), 0.1)
      let along = ((seatSize.height + width * cardRatio) / 2 + gap) / max(abs(way.height), 0.1)
      let share = min(across, along)
      return CGPoint(x: seat.x + way.width * share, y: seat.y + way.height * share)
    }
  }

  private static func touch(_ cards: [CGPoint], width: CGFloat) -> Bool {
    cards.indices.contains { first in
      cards.indices.contains { second in
        first < second && abs(cards[first].x - cards[second].x) < width
          && abs(cards[first].y - cards[second].y) < width * cardRatio
      }
    }
  }
}
