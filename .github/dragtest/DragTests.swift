import XCTest

@MainActor
final class DragTests: XCTestCase {
  let app = XCUIApplication()

  func seat(_ name: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND (label CONTAINS 'seat' OR label CONTAINS 'deals')", name)).firstMatch
  }

  func order(_ names: [String]) -> [String] {
    var places: [(name: String, frame: CGRect)] = []
    for name in names { places.append((name: name, frame: seat(name).frame)) }
    places.sort { (a: (name: String, frame: CGRect), b: (name: String, frame: CGRect)) -> Bool in
      if abs(a.frame.midY - b.frame.midY) > 20 { return a.frame.midY < b.frame.midY }
      return a.frame.midX < b.frame.midX
    }
    return places.map { $0.name }
  }

  func tab(_ name: String) {
    let button = app.buttons[name].firstMatch
    if !button.waitForExistence(timeout: 90) { say("no \(name)\n\(app.debugDescription)") }
    button.tap()
    sleep(3)
  }

  func shoot(_ name: String) {
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }

  func say(_ text: String) { print("DRAG \(Date().formatted(date: .omitted, time: .standard)) \(text)") }

  func expect(_ actual: [String], _ expected: [String], _ what: String) {
    say("\(actual == expected ? "PASS" : "FAIL") \(what): \(actual)")
    XCTAssertEqual(actual, expected, what)
  }

  func expect(_ ok: Bool, _ what: String) {
    say("\(ok ? "PASS" : "FAIL") \(what)")
    XCTAssertTrue(ok, what)
  }

  func drag(_ from: String, to: String) {
    seat(from).press(forDuration: 0.7, thenDragTo: seat(to), withVelocity: 150, thenHoldForDuration: 1.2)
    sleep(1)
  }

  func testDragging() {
    continueAfterFailure = true
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    sleep(2)
    tab("Players")
    say("title \(app.staticTexts["Players"].firstMatch.frame) button \(app.buttons["New player"].firstMatch.frame)")
    say("window \(app.windows.firstMatch.frame)")
    shoot("players")
    tab("Rulebook")
    shoot("rulebook")
    app.swipeUp()
    sleep(2)
    tab("Games")
    shoot("games")
    tab("New game")
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 60))
    field.tap()
    var names = ["Nora", "Max", "Lea", "Tom"]
    for name in names { field.typeText(name + "\n") }
    sleep(1)
    say("labels: \(app.buttons.allElementsBoundByIndex.prefix(14).map(\.label))")
    expect(order(names), ["Nora", "Max", "Lea", "Tom"], "start")

    shoot("table4")
    drag("Nora", to: "Lea")
    expect(order(names), ["Max", "Lea", "Nora", "Tom"], "Nora onto the third seat")
    expect(!app.buttons["Leaves the table"].exists, "no actions after a drag")
    expect(seat("Nora").label.contains("deals"), "Nora still deals")

    drag("Tom", to: "Max")
    expect(order(names), ["Tom", "Max", "Lea", "Nora"], "Tom onto the first seat")

    seat("Max").tap()
    expect(app.buttons["Leaves the table"].waitForExistence(timeout: 20), "tap opens the actions")
    sleep(1)
    app.buttons["Deals first"].firstMatch.tap()
    sleep(1)
    expect(seat("Max").label.contains("deals"), "Max deals")

    seat("Lea").press(forDuration: 0.8)
    expect(app.buttons["Leaves the table"].waitForExistence(timeout: 20), "holding without moving opens the actions")
    app.buttons["One seat later"].firstMatch.tap()
    sleep(1)
    expect(order(names), ["Tom", "Max", "Nora", "Lea"], "one seat later")

    field.tap()
    field.typeText("Omi\n")
    field.typeText("Alex\n")
    names += ["Omi", "Alex"]
    sleep(1)
    expect(order(names), ["Tom", "Max", "Nora", "Lea", "Omi", "Alex"], "six seats")
    shoot("six")
    if seat("Tom").frame.minY < 110 {
      let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35))
      middle.press(forDuration: 0.03, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 260)), withVelocity: 500, thenHoldForDuration: 0.3)
      sleep(1)
    }
    shoot("six-top")
    say("Tom \(seat("Tom").frame)")
    drag("Tom", to: "Omi")
    expect(order(names), ["Max", "Nora", "Lea", "Omi", "Tom", "Alex"], "into the second row")
    shoot("six-after")

    let before = seat("Nora").frame.midY
    let start = seat("Nora").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.03, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)), withVelocity: .fast, thenHoldForDuration: 0)
    sleep(1)
    let after = seat("Nora").exists ? seat("Nora").frame.midY : -999
    expect(after < before - 40, "swiping on a seat scrolls: \(before) -> \(after)")
    app.swipeDown()
    sleep(1)
    expect(order(names), ["Max", "Nora", "Lea", "Omi", "Tom", "Alex"], "same order after scrolling")
    app.buttons["Deal the first round"].firstMatch.tap()
    sleep(3)
    say("done")
  }
}

