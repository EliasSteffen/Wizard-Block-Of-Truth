import XCTest

@MainActor
final class StoreTests: XCTestCase {
  let app = XCUIApplication()
  var german = false

  func text(_ de: String, _ en: String) -> String { german ? de : en }

  func start(_ scheme: String, screen: String = "") {
    app.launchArguments = german
      ? ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-app.colorScheme", scheme]
      : ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB", "-app.colorScheme", scheme]
    app.launchEnvironment = ["SCREEN": screen]
    app.launch()
    let first = screen == "guest" ? text("Wie viele Stiche?", "How many tricks?") : text("Weiterspielen", "Continue")
    if !app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", first)).firstMatch.waitForExistence(timeout: 90) {
      print("STORE no \(first)\n\(app.debugDescription)")
    }
    sleep(3)
  }

  func shoot(_ name: String) {
    sleep(1)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
    picture.name = "\(german ? "de" : "en")-\(name)"
    picture.lifetime = .keepAlways
    add(picture)
    print("STORE \(picture.name!)")
  }

  func tap(_ de: String, _ en: String) {
    let label = text(de, en)
    let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    if button.waitForExistence(timeout: 60) {
      button.tap()
    } else {
      print("STORE missing \(label): \(app.buttons.allElementsBoundByIndex.prefix(25).map(\.label))")
      XCTFail("no button \(label)")
    }
    sleep(2)
  }

  func tab(_ de: String, _ en: String) {
    let button = app.buttons[text(de, en)].firstMatch
    _ = button.waitForExistence(timeout: 60)
    button.tap()
    sleep(2)
  }

  /// Until the tab bar is back.
  func back() {
    let players = app.buttons[text("Spieler", "Players")].firstMatch
    for _ in 0..<4 {
      app.navigationBars.buttons.element(boundBy: 0).tap()
      if players.waitForExistence(timeout: 8) { break }
    }
    sleep(3)
  }

  func tour() {
    continueAfterFailure = true
    for scheme in ["dark"] {
      start(scheme)
      shoot("games-\(scheme)")
      tap("Weiterspielen", "Continue")
      shoot("round-\(scheme)")
      back()
      tap("Freitagsrunde", "Friday table")
      tap("Ansagen eintragen", "Enter bets")
      app.buttons.matching(NSPredicate(format: "label == '2'")).firstMatch.tap()
      sleep(1)
      app.buttons.matching(NSPredicate(format: "label == '1'")).firstMatch.tap()
      shoot("bets-\(scheme)")
      tap("Abbrechen", "Cancel")
      back()
      tap("Hüttenabend", "Cabin night")
      shoot("over-\(scheme)")
      tap("Revanche", "Same table again")
      shoot("table-\(scheme)")
      tap("Abbrechen", "Cancel")
      back()
      tab("Spieler", "Players")
      shoot("players-\(scheme)")
      tap("Nora", "Nora")
      shoot("profile-\(scheme)")
      tab("Regelbuch", "Rulebook")
      shoot("rulebook-\(scheme)")
    }
  }

  func guest() {
    continueAfterFailure = true
    start("light", screen: "guest")
    app.buttons.matching(NSPredicate(format: "label == '1'")).firstMatch.tap()
    shoot("guest-light")
  }

  func testGermanGuest() { german = true; guest() }
  func testEnglishGuest() { german = false; guest() }
  func number(_ value: Int) {
    app.buttons.matching(NSPredicate(format: "label == %@", "\(value)")).firstMatch.tap()
    usleep(400_000)
  }

  func check(_ ok: Bool, _ what: String) {
    print("STORE \(ok ? "PASS" : "FAIL") \(what)")
    XCTAssertTrue(ok, what)
  }

  func has(_ label: String, _ seconds: TimeInterval = 20) -> Bool {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
      .waitForExistence(timeout: seconds)
  }

  func labels() -> [String] { app.buttons.allElementsBoundByIndex.map(\.label) }

  /// A round that was saved half-way, then a whole short game.
  func testPlay() {
    continueAfterFailure = true
    start("dark")
    tap("", "Continue")
    check(has("Round 7 of 15"), "round 7 is open")
    check(!labels().contains("Won"), "no empty won tricks: \(labels())")
    shoot("play-bets")
    tap("", "Enter won tricks")
    for value in [7, 0, 0, 0] { number(value) }
    shoot("play-tricks")
    tap("", "Enter the tricks")
    check(has("Round 8 of 15"), "saving the tricks starts round 8")
    check(!labels().contains("Finish the round"), "nothing left to finish")
    check(labels().contains { $0.contains("Enter bets") }, "the next bets are up")
    shoot("play-next")
    back()

    tap("", "Cabin night")
    tap("", "Same table again")
    tap("", "Maximus")
    tap("", "Deal the first round")
    for round in 1...5 {
      check(has("Round \(round) of 5"), "round \(round) of 5")
      tap("", "Enter bets")
      for _ in 0..<4 { number(0) }
      tap("", "Lock in the bets")
      if round == 1 { check(!labels().contains("Won"), "no won tricks after the bets") }
      tap("", "Enter won tricks")
      for value in [15, 0, 0, 0] { number(value) }
      if round == 5 { shoot("play-last") }
      tap("", round == 5 ? "Finish the game" : "Enter the tricks")
    }
    check(has("Same table again"), "the game is over")
    check(!labels().contains("Enter bets"), "no sixth round")
    shoot("play-over")
  }

  func testTrump() {
    continueAfterFailure = true
    start("dark")
    tap("", "Friday table")
    check(has("choose, Trump"), "no trump yet")
    shoot("trump-none")
    tap("", "choose, Trump")
    check(has("Round 6: trump"), "the suits are up")
    shoot("trump-sheet")
    tap("", "Green")
    check(has("Green, Trump"), "one tap and it is noted")
    shoot("trump-green")
    tap("", "Green, Trump")
    check(app.buttons["Green"].firstMatch.isSelected, "green is marked")
    app.buttons["Green"].firstMatch.tap()
    check(has("choose, Trump"), "tapping it again removes it")
    tap("", "choose, Trump")
    tap("", "None")
    check(has("None, Trump"), "no trump can be noted, too")
    tap("", "All rounds")
    shoot("trump-rounds")
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH '3, '")).firstMatch.tap()
    sleep(2)
    for _ in 0..<4 where !app.buttons["Yellow"].firstMatch.isHittable { app.swipeUp() }
    app.buttons["Yellow"].firstMatch.tap()
    shoot("trump-editor")
    tap("", "Save")
    check(has("Trump: Yellow"), "an earlier round can be corrected")
    shoot("trump-corrected")
  }

  /// The orb knows people from earlier games: it has a favorite before the first round is over.
  func testOrb() {
    continueAfterFailure = true
    start("dark", screen: "guests")
    for (index, last) in ["Card club", "Cabin night"].enumerated() {
      tap("", last)
      tap("", "Same table again")
      tap("", "Deal the first round")
      check(has("Round 1 of"), "\(last): round 1")
      check(has("orb", 10), "\(last): the orb already knows them: \(labels().filter { $0.contains("orb") })")
      shoot("orb-\(index)")
      let orb = app.buttons.matching(NSPredicate(format: "label CONTAINS 'orb'")).firstMatch
      if orb.exists { orb.tap(); sleep(2); shoot("orb-sheet-\(index)"); tap("", "Done") }
      back()
    }
  }

  func seat(_ name: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND (label CONTAINS ', seat' OR label CONTAINS ', deals')", name)).firstMatch
  }

  func order() -> [String] {
    ["Nora", "Max", "Lea", "Tom"].map { ($0, seat($0).frame.midX) }.sorted { $0.1 < $1.1 }.map { $0.0 }
  }

  /// Another dealer and another order in the middle of a game.
  func testTable() {
    continueAfterFailure = true
    start("dark")
    tap("", "Continue")
    check(has("Round 7 of 15"), "round 7 is open")
    tap("", "Change dealer and seating order")
    check(seat("Nora").waitForExistence(timeout: 30), "the table is open")
    check(order() == ["Nora", "Max", "Lea", "Tom"], "order before \(order())")
    check(seat("Lea").label.contains("deals"), "Lea deals")
    check(!app.buttons["Save the table"].firstMatch.isEnabled, "nothing to save yet")
    shoot("order-before")
    seat("Nora").press(forDuration: 0.7, thenDragTo: seat("Lea"), withVelocity: 150, thenHoldForDuration: 1.2)
    sleep(2)
    check(order() == ["Max", "Lea", "Nora", "Tom"], "order after dragging \(order())")
    seat("Nora").tap()
    check(app.buttons["Deals this round"].firstMatch.waitForExistence(timeout: 20), "tapping opens the actions")
    check(!labels().contains("Leaves the table"), "nobody can leave a running game")
    shoot("order-actions")
    app.buttons["Deals this round"].firstMatch.tap()
    sleep(2)
    check(seat("Nora").label.contains("deals"), "Nora deals")
    shoot("order-after")
    tap("", "Save the table")
    check(has("Nora, Dealer"), "the header shows the new dealer")
    check(has("Round 7 of 15"), "still round 7")
    shoot("order-round")
    tap("", "Enter won tricks")
    for value in [7, 0, 0, 0] { number(value) }
    tap("", "Enter the tricks")
    check(has("Round 8 of 15"), "round 8")
    check(has("Tom, Dealer"), "Tom deals next, as in the new order")
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dealer'")).firstMatch.tap()
    check(seat("Nora").waitForExistence(timeout: 30), "tapping the dealer opens the table")
    check(order() == ["Max", "Lea", "Nora", "Tom"], "the order is kept \(order())")
    shoot("order-next")
  }

  func testGerman() { german = true; tour() }
  func testEnglish() { german = false; tour() }
}
