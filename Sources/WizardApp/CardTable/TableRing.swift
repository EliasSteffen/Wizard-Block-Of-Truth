import Foundation

/// Who sits where around the table and how the cards lie on it. Seat 0 is the own one at the bottom, the others follow
/// clockwise in the order they play.
struct TableRing {
  /// Height of a card in relation to its width.
  static let cardRatio: CGFloat = 1.45
  /// How far the cards in a player's hand stick out above the seat.
  static let handOverhang: CGFloat = 14
  static let wonCardWidth: CGFloat = 14
  /// How far the table is tilted away, in degrees.
  static let tableTilt: Double = 34
  /// What that leaves of the height of anything lying on it.
  private static let foreshortening: CGFloat = 0.84

  /// Picture, name, bet and won tricks, the same for everyone.
  let seatSize: CGSize
  let seats: [CGPoint]
  let center: CGPoint
  let cardWidth: CGFloat
  /// Where a played card lies, seen from the center, how far it is turned, in degrees, and its size: what is further
  /// away is smaller.
  let cards: [(offset: CGSize, tilt: Double, scale: CGFloat)]

  private let radius: CGSize

  init(size: CGSize, count: Int, isCompact: Bool = false) {
    let seatSize = isCompact ? CGSize(width: 78, height: 78) : CGSize(width: 84, height: 98)
    let radius = CGSize(
      width: max(0, (size.width - seatSize.width) / 2),
      height: max(0, (size.height - Self.handOverhang - seatSize.height) / 2)
    )
    let center = CGPoint(x: size.width / 2, y: Self.handOverhang + seatSize.height / 2 + radius.height)

    let seats = (0..<count).map { Self.edge(at: Double($0) / Double(count), center, radius) }

    // The largest cards that lie between the seats, with some room for the turned corners.
    let spots = Self.spots(for: count)
    let columns = 2 * (spots.map { abs($0.x) }.max() ?? 0) + 1.08
    let rows = 2 * (spots.map { abs($0.y) }.max() ?? 0) + 1.04
    var width = min(
      74,
      (2 * radius.width - seatSize.width) / columns,
      (2 * radius.height - seatSize.height) / (rows * Self.cardRatio * Self.foreshortening)
    ).rounded(.down)
    func liesOnASeat(_ spot: (x: CGFloat, y: CGFloat, tilt: Double)) -> Bool {
      seats.contains { seat in
        let height = width * Self.cardRatio * Self.foreshortening
        return abs(center.x + spot.x * width * Self.scale(at: spot.y) - seat.x) < (width + seatSize.width) / 2
          && abs(center.y + spot.y * height - seat.y) < (height + seatSize.height) / 2
      }
    }
    while width > 30, spots.contains(where: liesOnASeat) { width -= 1 }
    let cardWidth = max(30, width)

    self.seatSize = seatSize
    self.radius = radius
    self.center = center
    self.cardWidth = cardWidth
    self.seats = seats
    cards = spots.map {
      let scale = Self.scale(at: $0.y)
      return (
        CGSize(width: $0.x * cardWidth * scale, height: $0.y * cardWidth * Self.cardRatio * Self.foreshortening),
        $0.tilt, scale
      )
    }
  }

  /// Middle of the cards in a player's hand, which are behind the picture.
  func hand(ofSeat index: Int) -> CGPoint {
    CGPoint(x: seats[index].x, y: seats[index].y - seatSize.height / 2 + 2)
  }

  /// Middle of the tricks a player has won, at the lower end of the seat.
  func wonTricks(ofSeat index: Int) -> CGPoint {
    CGPoint(x: seats[index].x, y: seats[index].y + (seatSize.height - Self.wonCardWidth * Self.cardRatio) / 2)
  }

  /// A point on the edge of the table top, narrower at the far end. It begins below the bets of those who sit there and
  /// ends in front of the own seat. `turn` runs clockwise from 0 to 1.
  func edge(at turn: Double) -> CGPoint {
    let top = center.y - radius.height + seatSize.height * 0.4
    let bottom = center.y + radius.height - 16
    let middle = CGPoint(x: center.x, y: (top + bottom) / 2)
    let half = CGSize(width: max(0, radius.width - 30), height: max(1, (bottom - top) / 2))
    var point = Self.edge(at: turn, middle, half)
    point.x = middle.x + (point.x - middle.x) * Self.scale(at: (point.y - middle.y) / half.height)
    return point
  }

  /// `depth` runs from about -1 at the far end of the table to 1 at the near one.
  private static func scale(at depth: CGFloat) -> CGFloat { 1 + 0.12 * depth }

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

  /// Everyone puts their card down on their side of the pile, not quite straight. The cards overlap a little, but what is
  /// in their upper left corners stays in sight. In card widths and heights.
  private static func spots(for count: Int) -> [(x: CGFloat, y: CGFloat, tilt: Double)] {
    switch count {
    case ...2:
      return [(-0.18, 0.43, -4), (0.18, -0.43, 6)]
    case 3:
      return [(0, 0.44, -4), (-0.47, -0.44, 6), (0.47, -0.44, -7)]
    case 4:
      return [(0, 0.46, -4), (-0.88, 0.03, 8), (0, -0.46, 5), (0.88, -0.03, -7)]
    case 5:
      return [(0, 0.53, -4), (-0.93, 0.51, 7), (-0.47, -0.53, -5), (0.47, -0.53, 5), (0.93, 0.51, -7)]
    default:
      return [
        (0, 0.53, -4), (-0.93, 0.51, 7), (-0.93, -0.51, 5), (0, -0.53, -6), (0.93, -0.51, -8), (0.93, 0.51, 6),
      ]
    }
  }
}
