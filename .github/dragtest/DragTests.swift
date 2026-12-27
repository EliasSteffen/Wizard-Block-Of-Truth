import XCTest

@MainActor
final class DragTests: XCTestCase {
  let app = XCUIApplication()

  func tile(_ v: Int, _ i: Int) -> XCUIElement { app.descendants(matching: .any)["t\(v)\(i)"].firstMatch }
  func log(_ v: Int) -> String { app.staticTexts["log\(v)"].label }

  func testVariants() {
    continueAfterFailure = true
    app.launch()
    XCTAssertTrue(tile(1, 0).waitForExistence(timeout: 90))
    sleep(2)
    for v in 1...8 {
      let still = log(v)
      tile(v, 0).tap()
      let tapped = log(v)
      tile(v, 0).press(forDuration: 0.7, thenDragTo: tile(v, 2), withVelocity: 200, thenHoldForDuration: 0.6)
      let dragged = log(v)
      let before = tile(v, 1).frame.midY
      let from = tile(v, 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      from.press(forDuration: 0.03, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -100)), withVelocity: 600, thenHoldForDuration: 0.2)
      let after = tile(v, 1).frame.midY
      print("DRAG v\(v) | \(still) | tap: \(tapped) | drag: \(dragged) | scroll \(Int(before - after)): \(log(v))")
      if before - after > 5 {
        let gap = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.4))
        gap.press(forDuration: 0.03, thenDragTo: gap.withOffset(CGVector(dx: 0, dy: 250)), withVelocity: 600, thenHoldForDuration: 0.2)
        sleep(1)
      }
    }
    print("DRAG done")
  }
}
