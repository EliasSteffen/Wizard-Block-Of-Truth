import AppKit
import CoreText
import SwiftUI
import XCTest
@testable import WizardApp
@testable import WizardCardPlay
@testable import WizardDomain
@testable import WizardNet

@MainActor
final class ZZRenderTests: XCTestCase {
  @Observable
  private final class StillTable: CardTablePlaying {
    let snapshot: TableSnapshot
    let isReady = true
    let refusal: String? = nil
    let hosting: (any CardTableHosting)? = nil
    init(_ view: SeatView) { snapshot = TableSnapshot(view: view, presence: [:]) }
    func send(_ action: SeatAction) {}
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

  private func render(_ name: String, _ view: SeatView, _ size: CGSize) throws {
    let screen = CardTableView(table: StillTable(view), onShowFinalStandings: {}) { EmptyView() }
      .frame(width: size.width, height: size.height)
      .environment(\.colorScheme, .dark)
    let host = NSHostingView(rootView: screen)
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
    host.layoutSubtreeIfNeeded()
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    let data = try XCTUnwrap(rep.representation(using: .jpeg, properties: [.compressionFactor: 0.6]))
    let text = data.base64EncodedString()
    var start = text.startIndex
    while start < text.endIndex {
      let end = text.index(start, offsetBy: 3000, limitedBy: text.endIndex) ?? text.endIndex
      print("PIC \(name) \(text[start..<end])")
      start = end
    }
  }

  func testRender() throws {
    _ = NSApplication.shared
    let font = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Wizard-Block-Of-Truth/Fonts/GrenzeGotischLining-SemiBold.ttf")
    CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
    let isBetting: (SeatView) -> Bool = { if case .bet = $0.options { true } else { false } }
    let isPlaying: (SeatView) -> Bool = {
      if case .play = $0.options { ($0.trick?.plays.count ?? 0) >= 2 && $0.lastTrick != nil } else { false }
    }
    let phone = CGSize(width: 393, height: 715), small = CGSize(width: 375, height: 603)
    try render("a", view(players: 4, round: 1, until: isBetting), phone)
    try render("b", view(players: 4, round: 2, until: isPlaying), phone)
    try render("c", view(players: 6, round: 8, until: isPlaying), phone)
    try render("d", view(players: 5, round: 7, until: isBetting), small)
    try render("e", view(players: 3, round: 5, until: isPlaying), small)
  }
}
