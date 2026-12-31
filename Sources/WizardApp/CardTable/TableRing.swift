import Foundation

/// Who sits where around the table and where their cards lie. Seat 0 is the own one at the bottom, the others follow
/// clockwise in the order they play.
struct TableRing: Equatable {
  /// Height of a card in relation to its width.
  static let cardRatio: CGFloat = 1.45
  private static let gap: CGFloat = 4

  let count: Int
  /// Of the others, whose name and bet are below their picture.
  let seatSize: CGSize
  /// The own seat is flat, that leaves more room for cards.
  let ownSeatSize: CGSize
  let cardWidth: CGFloat
  let cards: [CGPoint]
  /// Middle of the free space between the seats.
  let center: CGPoint

  private let middle: CGPoint
  private let radius: CGSize

  init(size: CGSize, count: Int, isCompact: Bool = false) {
    let seatSize = CGSize(width: isCompact ? 78 : 84, height: isCompact ? 88 : 98)
    let ownSeatSize = CGSize(width: count > 5 ? 160 : 176, height: 46)
    let top = seatSize.height / 2
    let bottom = size.height - ownSeatSize.height / 2
    self.count = count
    self.seatSize = seatSize
    self.ownSeatSize = ownSeatSize
    middle = CGPoint(x: size.width / 2, y: (top + bottom) / 2)
    radius = CGSize(width: max(0, (size.width - seatSize.width) / 2), height: max(0, (bottom - top) / 2))
    center = CGPoint(x: size.width / 2, y: (seatSize.height + size.height - ownSeatSize.height) / 2)

    // The largest cards that don't touch each other.
    var width: CGFloat = count > 4 ? 52 : count == 4 ? 58 : 72
    var cards = Self.cards(
      width: width, seats: Self.seats(count, middle, radius), own: ownSeatSize, others: seatSize, center: center
    )
    while width > 34, Self.touch(cards, width: width) {
      width -= 2
      cards = Self.cards(
        width: width, seats: Self.seats(count, middle, radius), own: ownSeatSize, others: seatSize, center: center
      )
    }
    cardWidth = width
    self.cards = cards
  }

  var seats: [CGPoint] { Self.seats(count, middle, radius) }

  func size(ofSeat index: Int) -> CGSize { index == 0 ? ownSeatSize : seatSize }

  /// A point on the edge of the table. `turn` runs clockwise from 0 (the own seat) to 1.
  func edge(at turn: Double) -> CGPoint {
    Self.edge(at: turn, middle, radius)
  }

  /// Which way play goes on at this point of the edge, in radians.
  func direction(at turn: Double) -> Double {
    let from = edge(at: turn - 0.005), to = edge(at: turn + 0.005)
    return atan2(to.y - from.y, to.x - from.x)
  }

  // MARK: - Geometry

  private static func seats(_ count: Int, _ middle: CGPoint, _ radius: CGSize) -> [CGPoint] {
    (0..<count).map { edge(at: Double($0) / Double(count), middle, radius) }
  }

  /// A circle that is a little fuller at the corners, which gives the cards inside more room.
  private static func edge(at turn: Double, _ middle: CGPoint, _ radius: CGSize) -> CGPoint {
    let angle = .pi / 2 + turn * 2 * .pi
    func fuller(_ value: Double) -> Double { (value < 0 ? -1 : 1) * pow(abs(value), 0.7) }
    return CGPoint(
      x: middle.x + radius.width * fuller(cos(angle)),
      y: middle.y + radius.height * fuller(sin(angle))
    )
  }

  /// Each card lies on the way from its seat to the center, right in front of the seat.
  private static func cards(
    width: CGFloat, seats: [CGPoint], own: CGSize, others: CGSize, center: CGPoint
  ) -> [CGPoint] {
    seats.enumerated().map { index, seat in
      let size = index == 0 ? own : others
      let way = CGSize(width: center.x - seat.x, height: center.y - seat.y)
      let across = ((size.width + width) / 2 + gap) / max(abs(way.width), 0.1)
      let along = ((size.height + width * cardRatio) / 2 + gap) / max(abs(way.height), 0.1)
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
