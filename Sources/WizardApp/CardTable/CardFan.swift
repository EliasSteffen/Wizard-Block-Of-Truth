import Foundation

/// How cards are held in a hand: on an arc, each leaning a little more to the right than the one before.
struct CardFan: Equatable {
  /// The part of a card that shows next to its neighbour if there is enough room.
  private static let naturalStep: CGFloat = 0.62

  /// Middle of each card, seen from the upper left corner of the fan.
  let centers: [CGPoint]
  let size: CGSize

  /// `lean` is the angle between two neighbours, `spread` the most there is between the first and the last card.
  init(count: Int, card: CGSize, maxWidth: CGFloat, lean: Double, spread: Double) {
    let angles = (0..<count).map { Self.angle(of: $0, in: count, lean: lean, spread: spread) }
    guard let last = angles.last, last > 0 else {
      centers = angles.map { _ in CGPoint(x: card.width / 2, y: card.height / 2) }
      size = count == 0 ? .zero : card
      return
    }
    func width(at angle: Double) -> CGFloat { card.width * cos(angle) + card.height * abs(sin(angle)) }
    func height(at angle: Double) -> CGFloat { card.width * abs(sin(angle)) + card.height * cos(angle) }

    let natural = card.width * Self.naturalStep / (angles[1] - angles[0])
    let radius = max(0, min(natural, (maxWidth - width(at: last)) / (2 * sin(last))))
    let total = 2 * radius * sin(last) + width(at: last)
    let onArc = angles.map { CGPoint(x: total / 2 + radius * sin($0), y: radius * (1 - cos($0))) }
    let top = zip(onArc, angles).map { $0.y - height(at: $1) / 2 }.min() ?? 0
    let bottom = zip(onArc, angles).map { $0.y + height(at: $1) / 2 }.max() ?? 0
    centers = onArc.map { CGPoint(x: $0.x, y: $0.y - top) }
    size = CGSize(width: total, height: bottom - top)
  }

  /// How far a card leans, in radians. The middle one stands upright.
  static func angle(of index: Int, in count: Int, lean: Double, spread: Double) -> Double {
    guard count > 1 else { return 0 }
    let step = min(lean, spread / Double(count - 1)) * .pi / 180
    return (Double(index) - Double(count - 1) / 2) * step
  }
}
