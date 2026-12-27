import Foundation

/// Where the seats of a table are on screen: equal cells, filled row by row. Points are relative to the grid.
struct SeatGridLayout: Equatable {
  static let columnSpacing: CGFloat = 4
  static let rowSpacing: CGFloat = 14

  var seatCount: Int
  var size: CGSize

  var columns: Int { seatCount > 4 ? 3 : max(2, seatCount) }
  var rows: Int { max(1, (seatCount + columns - 1) / columns) }

  var cell: CGSize {
    CGSize(
      width: max(0, (size.width - Self.columnSpacing * CGFloat(columns - 1)) / CGFloat(columns)),
      height: max(0, (size.height - Self.rowSpacing * CGFloat(rows - 1)) / CGFloat(rows))
    )
  }

  func center(of index: Int) -> CGPoint {
    CGPoint(
      x: CGFloat(index % columns) * (cell.width + Self.columnSpacing) + cell.width / 2,
      y: CGFloat(index / columns) * (cell.height + Self.rowSpacing) + cell.height / 2
    )
  }

  /// The seat a finger is on, `nil` between and next to the seats.
  func index(at point: CGPoint) -> Int? {
    guard let index = nearestIndex(to: point) else { return nil }
    let center = center(of: index)
    guard abs(point.x - center.x) <= cell.width / 2, abs(point.y - center.y) <= cell.height / 2 else { return nil }
    return index
  }

  /// The seat closest to a point, also when it is outside the grid.
  func nearestIndex(to point: CGPoint) -> Int? {
    guard seatCount > 0, cell.width > 0, cell.height > 0 else { return nil }
    return (0..<seatCount).min { squaredDistance(from: point, to: $0) < squaredDistance(from: point, to: $1) }
  }

  private func squaredDistance(from point: CGPoint, to index: Int) -> CGFloat {
    let center = center(of: index)
    let (x, y) = (point.x - center.x, point.y - center.y)
    return x * x + y * y
  }
}
