import SwiftUI

/// Hexagon standing on a corner, the outline of the cube in the app icon.
struct HexagonShape: InsettableShape {
  var inset: CGFloat = 0

  func path(in rect: CGRect) -> Path {
    let rect = rect.insetBy(dx: inset, dy: inset)
    var path = Path()
    path.addLines([
      CGPoint(x: rect.midX, y: rect.minY),
      CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.25),
      CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.75),
      CGPoint(x: rect.midX, y: rect.maxY),
      CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.75),
      CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.25),
    ])
    path.closeSubpath()
    return path
  }

  func inset(by amount: CGFloat) -> HexagonShape {
    HexagonShape(inset: inset + amount)
  }
}

/// A bar with pointed ends (buttons, round marks).
struct PointedBarShape: Shape {
  /// Width of each point.
  var point: CGFloat = 16

  func path(in rect: CGRect) -> Path {
    let point = min(point, rect.width / 2)
    var path = Path()
    path.addLines([
      CGPoint(x: rect.minX + point, y: rect.minY),
      CGPoint(x: rect.maxX - point, y: rect.minY),
      CGPoint(x: rect.maxX, y: rect.midY),
      CGPoint(x: rect.maxX - point, y: rect.maxY),
      CGPoint(x: rect.minX + point, y: rect.maxY),
      CGPoint(x: rect.minX, y: rect.midY),
    ])
    path.closeSubpath()
    return path
  }
}

/// A block with cut upper corners (podium). With a `cut` of half the width it ends in a point (chart columns).
struct CutTopShape: Shape {
  var cut: CGFloat = 12
  /// Height of the cut in relation to its width.
  var slope: CGFloat = 1

  func path(in rect: CGRect) -> Path {
    let cut = min(cut, rect.width / 2)
    let drop = min(cut * slope, rect.height)
    var path = Path()
    path.addLines([
      CGPoint(x: rect.minX, y: rect.maxY),
      CGPoint(x: rect.minX, y: rect.minY + drop),
      CGPoint(x: rect.minX + cut, y: rect.minY),
      CGPoint(x: rect.maxX - cut, y: rect.minY),
      CGPoint(x: rect.maxX, y: rect.minY + drop),
      CGPoint(x: rect.maxX, y: rect.maxY),
    ])
    path.closeSubpath()
    return path
  }
}
