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
  static let foreshortening: CGFloat = 0.84
  static let frameWidth: CGFloat = 8

  /// Picture, name, bet and won tricks, the same for everyone.
  let seatSize: CGSize
  let seats: [CGPoint]
  let center: CGPoint
  let cardWidth: CGFloat
  /// Where a played card lies, seen from the center, how far it is turned, in degrees, and its size: what is further
  /// away is smaller.
  let cards: [(offset: CGSize, tilt: Double, scale: CGFloat)]

  private let surface: Surface

  init(size: CGSize, count: Int, isCompact: Bool = false) {
    let seatSize = isCompact ? CGSize(width: 78, height: 78) : CGSize(width: 84, height: 98)
    let radius = CGSize(
      width: max(0, (size.width - seatSize.width) / 2),
      height: max(0, (size.height - Self.handOverhang - seatSize.height) / 2)
    )
    let center = CGPoint(x: size.width / 2, y: Self.handOverhang + seatSize.height / 2 + radius.height)

    let seats = (0..<count).map { Self.place(at: Double($0) / Double(count), center, radius) }
    let surface = Surface(seats: seats, seatSize: seatSize, center: center, radius: radius)

    // The largest cards that lie between the seats, with some room for the turned corners.
    let spots = Self.spots(for: count)
    let columns = 2 * (spots.map { abs($0.x) }.max() ?? 0) + 1.08
    let rows = 2 * (spots.map { abs($0.y) }.max() ?? 0) + 1.04
    var width = min(
      74,
      (2 * radius.width - seatSize.width) / columns,
      (2 * radius.height - seatSize.height) / (rows * Self.cardRatio * Self.foreshortening)
    ).rounded(.down)
    func hasNoRoom(_ spot: (x: CGFloat, y: CGFloat, tilt: Double)) -> Bool {
      let height = width * Self.cardRatio * Self.foreshortening
      let x = spot.x * width * Self.scale(at: spot.y), y = center.y + spot.y * height
      // A little more than half a card, because they are turned.
      return abs(x) + width * 0.56 > surface.halfWidth(at: y) - Self.frameWidth
        || seats.contains {
          abs(center.x + x - $0.x) < (width + seatSize.width) / 2 && abs(y - $0.y) < (height + seatSize.height) / 2
        }
    }
    while width > 30, spots.contains(where: hasNoRoom) { width -= 1 }
    let cardWidth = max(30, width)

    self.seatSize = seatSize
    self.surface = surface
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

  /// The corners of the table top, beginning with the far left one. `inset` leaves out the frame.
  func tableCorners(inset: CGFloat = 0) -> [CGPoint] {
    let top = surface.top + inset * 0.7, bottom = surface.bottom - inset
    let far = surface.halfWidth(at: top) - inset, near = surface.halfWidth(at: bottom) - inset
    return [
      CGPoint(x: center.x - far, y: top), CGPoint(x: center.x + far, y: top),
      CGPoint(x: center.x + near, y: bottom), CGPoint(x: center.x - near, y: bottom),
    ]
  }

  /// How large a card looks; `depth` runs from about -1 at the far end of the table to 1 at the near one.
  private static func scale(at depth: CGFloat) -> CGFloat { 1 + 0.12 * depth }

  // MARK: - Geometry

  /// The rectangular table, which looks narrower at its far end.
  private struct Surface {
    /// Below the bets of those who sit at the far end.
    let top: CGFloat
    /// The own seat is at the near edge.
    let bottom: CGFloat
    /// Halfway between them.
    let halfWidth: CGFloat

    init(seats: [CGPoint], seatSize: CGSize, center: CGPoint, radius: CGSize) {
      let top = center.y - radius.height + seatSize.height * 0.4
      let bottom = max(top + 1, center.y + radius.height - 14)
      // Ends in front of the names of everyone at its sides.
      let sides = seats.filter { abs($0.x - center.x) > 1 && $0.y > top }
      let widths = sides.map { seat in
        (abs(seat.x - center.x) - 34) / Self.widening(at: seat.y, top: top, bottom: bottom)
      }
      self.top = top
      self.bottom = bottom
      halfWidth = max(0, widths.min() ?? radius.width - 34)
    }

    func halfWidth(at y: CGFloat) -> CGFloat { halfWidth * Self.widening(at: y, top: top, bottom: bottom) }

    private static func widening(at y: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
      1 + 0.2 * (2 * (y - top) / (bottom - top) - 1)
    }
  }

  /// Around the table, on a circle that is a little fuller at the corners. `turn` runs clockwise from 0 to 1.
  private static func place(at turn: Double, _ center: CGPoint, _ radius: CGSize) -> CGPoint {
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
      // Of three cards side by side the middle one lies closer to its player at the end of the table.
      return [
        (0, 0.7, -4), (-0.93, 0.48, 7), (-0.93, -0.48, 5), (0, -0.7, -6), (0.93, -0.48, -8), (0.93, 0.48, 6),
      ]
    }
  }
}
