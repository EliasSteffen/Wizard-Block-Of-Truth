import AppKit
import CoreText
import SwiftData
import SwiftUI
import XCTest
@testable import WizardApp
@testable import WizardCardPlay
@testable import WizardDomain
@testable import WizardNet

/// Reads the German texts straight from the catalog, which only the Xcode project compiles.
private final class GermanBundle: Bundle, @unchecked Sendable {
  nonisolated(unsafe) static var texts: [String: String] = [:]

  static func load(from file: URL) throws {
    let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    for (key, entry) in catalog?["strings"] as? [String: [String: Any]] ?? [:] {
      let german = (entry["localizations"] as? [String: [String: Any]])?["de"]
      texts[key] = (german?["stringUnit"] as? [String: Any])?["value"] as? String
    }
    object_setClass(Bundle.main, GermanBundle.self)
  }

  override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
    Self.texts[key] ?? super.localizedString(forKey: key, value: value, table: tableName)
  }
}

@MainActor
final class ZZRenderTests: XCTestCase {
  @Observable
  final class StillTable: CardTablePlaying {
    var snapshot: TableSnapshot
    let isReady = true
    let refusal: String? = nil
    let hosting: (any CardTableHosting)? = nil
    init(_ view: SeatView) { snapshot = TableSnapshot(view: view, presence: [:]) }
    func send(_ action: SeatAction) { print("SENT \(action)") }
    func screenDidChange(isOpen: Bool) { print("OPEN \(isOpen)") }
    func screenDidShow(_ view: SeatView) { print("SHOWN \(view.stage)") }
  }

  private func view(players count: Int, round: Int, until isDone: (SeatView) -> Bool) throws -> SeatView {
    let names = ["Host", "Merlin", "Morgana", "Circe", "Gandalf", "Medea"]
    let players = (0..<count).map { Player(id: UUID(), name: names[$0], isComputer: $0 > 0) }
    for _ in 0..<60 {
      var game = try Game(
        id: UUID(), name: "Test", mode: .cardPlay, players: players, rules: GameRules(specialCards: SpecialCard.edition30)
      )
      try game.apply(.startNewGame(startingDealer: players[0].id))
      var table = try CardTable(game: game)
      while table.stage != .finished {
        let own = table.view(for: players[0].id)
        if own.roundIndex == round, isDone(own) { return own }
        if own.roundIndex > round { break }
        let seat = try XCTUnwrap(table.stage.waitingFor.first)
        try table.apply(
          try XCTUnwrap(HeuristicAgent().action(for: table.view(for: seat))), by: seat, shuffler: SystemShuffler()
        )
      }
    }
    throw XCTSkip("no such moment")
  }

  /// What the window server shows, with 3D and blur, unlike `cacheDisplay`.
  private func photo(of window: NSWindow) -> NSBitmapImageRep? {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", file.path]
    guard (try? process.run()) != nil else { return nil }
    let deadline = Date().addingTimeInterval(4)
    while process.isRunning, Date() < deadline { usleep(10_000) }
    if process.isRunning { process.terminate() }
    defer { try? FileManager.default.removeItem(at: file) }
    return (try? Data(contentsOf: file)).flatMap { NSBitmapImageRep(data: $0) }
  }

  private func picture(_ name: String, of host: NSView) throws {
    host.layoutSubtreeIfNeeded()
    let rep: NSBitmapImageRep
    if let photo = photo(of: try XCTUnwrap(host.window)) {
      rep = photo
    } else {
      print("NOPHOTO \(name)")
      rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
    }
    let text = try XCTUnwrap(rep.representation(using: .jpeg, properties: [.compressionFactor: 0.6])).base64EncodedString()
    var start = text.startIndex
    var part = 0
    while start < text.endIndex {
      let end = text.index(start, offsetBy: 3000, limitedBy: text.endIndex) ?? text.endIndex
      print("PIC \(name) \(part) \(text[start..<end]) END")
      start = end
      part += 1
    }
  }

  /// A tap at `point`, seen from the upper left corner.
  private func tap(_ point: CGPoint, in host: NSView) {
    guard let window = host.window else { return }
    let place = CGPoint(x: point.x, y: host.bounds.height - point.y)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      if let event = NSEvent.mouseEvent(
        with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      ) {
        window.sendEvent(event)
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    }
  }

  private func render(_ name: String, _ view: SeatView, _ size: CGSize, tapping point: CGPoint? = nil, then next: [(TimeInterval, SeatView)] = []) throws {
    let table = StillTable(view)
    let screen = CardTableView(table: table, onShowFinalStandings: {}) { EmptyView() }
      .frame(width: size.width, height: size.height)
      .environment(\.colorScheme, .dark)
      .environment(\._accessibilityReduceMotion, false)
    let host = NSHostingView(rootView: screen)
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    if next.isEmpty {
      if let point {
        tap(point, in: host)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
      }
      try picture(name, of: host)
    }
    let start = Date()
    for (index, step) in next.enumerated() {
      if table.snapshot.view != step.1 { table.snapshot = TableSnapshot(view: step.1, presence: [:]) }
      if index == 1, let point { tap(point, in: host) }
      RunLoop.main.run(until: Date().addingTimeInterval(step.0))
      print("TIME \(name)\(index) \(Date().timeIntervalSince(start))")
      try picture("\(name)\(index)", of: host)
    }
  }

  /// The views from the first seat, from `isDone` on for some more moves.
  private func views(players count: Int, round: Int, moves: Int, from isDone: (SeatView) -> Bool) throws -> [SeatView] {
    let players = (0..<count).map { Player(id: UUID(), name: ["Host", "Merlin", "Morgana", "Circe"][$0]) }
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players, rules: GameRules())
    try game.apply(.startNewGame(startingDealer: players[0].id))
    var table = try CardTable(game: game)
    var found: [SeatView] = []
    while table.stage != .finished, found.count <= moves {
      let own = table.view(for: players[0].id)
      if !found.isEmpty || (own.roundIndex >= round && isDone(own)) { found.append(own) }
      let seat = try XCTUnwrap(table.stage.waitingFor.first)
      try table.apply(
        try XCTUnwrap(HeuristicAgent().action(for: table.view(for: seat))), by: seat, shuffler: SystemShuffler()
      )
    }
    return found
  }

  func testRender() throws {
    _ = NSApplication.shared
    let font = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Wizard-Block-Of-Truth/Fonts/GrenzeGotischLining-SemiBold.ttf")
    CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
    try GermanBundle.load(
      from: font.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Localizable.xcstrings")
    )
    let phone = CGSize(width: 393, height: 715), tall = CGSize(width: 393, height: 980)
    let people = [("Elias", PlayerAvatar.owl, PlayerColor.cyan), ("Nora", .cat, .magenta), ("Max", .fox, .amber),
      ("Leonie", .moon, .green), ("Tom", .toad, .violet)]
      .map { PlayerProfile(id: UUID(), name: $0.0, avatar: $0.1, color: $0.2) }
    var setup = NewGameSetup()
    setup.mode = .cardPlay
    try show("a", NewGameView(setup: setup) { _ in }, people, phone)
    try show("b", NewGameView(setup: setup) { _ in }, [], phone)
    setup.table.sitDown(as: people[0].identity)
    try show("c", NewGameView(setup: setup) { _ in }, people, tall)
    setup.table.fillWithComputers(upTo: 3)
    try show("d", NewGameView(setup: setup) { _ in }, people, tall)
    setup.table.add(people[1].identity)
    try show("e", NewGameView(setup: setup) { _ in }, people, tall)

    let clouded: (SeatView) -> Bool = { $0.betChange.map { change in change.seat != $0.seat } ?? false }
    let cloudedDuring: (SeatView) -> Bool = {
      if case .playing = $0.stage { clouded($0) } else { false }
    }
    let cloudedAtTheEnd: (SeatView) -> Bool = {
      if case .readyToDeal = $0.stage { clouded($0) } else { false }
    }
    for (name, isDone, count) in [("f", cloudedDuring, 4), ("g", cloudedAtTheEnd, 4)] {
      for round in 2..<14 {
        if let found = try? view(players: count, round: round, until: isDone) {
          try render(name, found, phone)
          break
        }
      }
    }

    // The list with one game of every kind.
    let archive = GameArchive()
    var sources: [GameArchive.Source] = []
    for (index, kind) in [GameMode.cardPlay, .singlePhone, .multiPhone, .cardPlay].enumerated() {
      let players = kind == .cardPlay
        ? [Player(id: UUID(), name: "Elias", profileId: people[0].id)]
          + ["Merlin", "Morgana"].map { Player(id: UUID(), name: $0, isComputer: true) }
        : people.prefix(4).map { Player(id: UUID(), name: $0.name, profileId: $0.id) }
      var game = try Game(id: UUID(), name: "\(index + 27). Dez. 2026", mode: kind, players: players)
      try game.apply(.startNewGame(startingDealer: players[0].id))
      sources.append(
        .init(id: game.id, name: game.name, createdAt: .now, updatedAt: .now, json: try GameCodec.encode(game))
      )
    }
    let loaded = expectation(description: "loaded")
    Task {
      await archive.update(from: sources)
      loaded.fulfill()
    }
    wait(for: [loaded], timeout: 10)
    try show("h", GameListView(), people, phone, archive: archive)
    try show("i", SettingsView(), people, phone)
    try show("z", SettingsView(), people, CGSize(width: 200, height: 200))
  }

  private func show(
    _ name: String, _ screen: some View, _ people: [PlayerProfile], _ size: CGSize, archive: GameArchive = GameArchive()
  ) throws {
    let container = try ModelContainer(
      for: GameSnapshotEntity.self, PlayerProfileEntity.self, CardTableEntity.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    let host = NSHostingView(
      rootView: screen
        .environment(\.profileDirectory, ProfileDirectory(people))
        .environment(archive)
        .environmentObject(MultiplayerCoordinator())
        .modelContainer(container)
        .environment(\.colorScheme, .dark)
        .frame(width: size.width, height: size.height)
    )
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    try picture(name, of: host)
  }
}
