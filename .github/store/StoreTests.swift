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

  func testGerman() { german = true; tour() }
  func testEnglish() { german = false; tour() }
}
