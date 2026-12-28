import Foundation
import XCTest
@testable import WizardApp

final class SeatGridLayoutTests: XCTestCase {
  func testUpToFourSeatsShareOneRow() {
    for count in 2...4 {
      let layout = SeatGridLayout(seatCount: count, size: CGSize(width: 340, height: 100))
      XCTAssertEqual(layout.columns, count)
      XCTAssertEqual(layout.rows, 1)
      XCTAssertEqual(layout.center(of: 0).y, 50, accuracy: 0.01)
    }
  }

  func testEverySeatIsFoundAtItsCenter() {
    for count in 1...6 {
      let layout = SeatGridLayout(seatCount: count, size: CGSize(width: 340, height: count > 4 ? 214 : 100))
      for index in 0..<count {
        XCTAssertEqual(layout.index(at: layout.center(of: index)), index)
        XCTAssertEqual(layout.nearestIndex(to: layout.center(of: index)), index)
      }
    }
  }

  func testPlaceWithoutASeatPicksUpNobodyButDropsOnTheNearest() {
    // Five seats in two rows of three: the last place is empty.
    let layout = SeatGridLayout(seatCount: 5, size: CGSize(width: 308, height: 214))
    let empty = CGPoint(x: 258, y: 164)
    XCTAssertNil(layout.index(at: empty))
    XCTAssertEqual(layout.nearestIndex(to: empty), 4)
    XCTAssertEqual(layout.nearestIndex(to: CGPoint(x: -80, y: -40)), 0)
    XCTAssertEqual(layout.nearestIndex(to: CGPoint(x: 900, y: 20)), 2)
  }

  func testNothingToFindBeforeTheGridHasASize() {
    XCTAssertNil(SeatGridLayout(seatCount: 4, size: .zero).nearestIndex(to: .zero))
    XCTAssertNil(SeatGridLayout(seatCount: 0, size: CGSize(width: 300, height: 100)).index(at: .zero))
  }
}
