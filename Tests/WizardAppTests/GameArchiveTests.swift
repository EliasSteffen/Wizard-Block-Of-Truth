import Foundation
import XCTest
import WizardDomain
@testable import WizardApp

@MainActor
final class GameArchiveTests: XCTestCase {
  private let nora = UUID()

  private func source(name: String, created: TimeInterval, bet: Int) throws -> GameArchive.Source {
    let players = [Player(id: UUID(), name: "Nora", profileId: nora), Player(id: UUID(), name: "Max")]
    var game = try Game(id: UUID(), name: name, mode: .singlePhone, players: players, rules: GameRules())
    try game.apply(.startNewGame(startingDealer: players[0].id))
    for (player, bet) in zip(players, [bet, 0]) {
      try game.apply(.submitBet(playerId: player.id, roundIndex: 0, bet: bet))
      try game.apply(.submitGot(playerId: player.id, roundIndex: 0, got: player.id == players[0].id ? 1 : 0))
    }
    try game.apply(.finalizeCurrentRound())
    let created = Date(timeIntervalSince1970: created)
    return .init(id: game.id, name: name, createdAt: created, updatedAt: created, json: try GameCodec.encode(game))
  }

  func testKeepsTheOrderAndReadsEveryGame() async throws {
    let newer = try source(name: "Newer", created: 200, bet: 1)
    let older = try source(name: "Older", created: 100, bet: 0)
    let archive = GameArchive()
    XCTAssertFalse(archive.isLoaded)

    await archive.update(from: [newer, older])

    XCTAssertTrue(archive.isLoaded)
    XCTAssertEqual(archive.entries.map(\.name), ["Newer", "Older"])
    XCTAssertEqual(archive.gamesByAge.map(\.name), ["Older", "Newer"])
    XCTAssertEqual(archive.statistics(of: nora).rounds, 2)
    XCTAssertEqual(archive.statistics(of: nora).hits, 1)
  }

  func testStatisticsFollowChangedAndDeletedGames() async throws {
    let first = try source(name: "First", created: 100, bet: 1)
    var second = try source(name: "Second", created: 200, bet: 0)
    let archive = GameArchive()
    await archive.update(from: [second, first])
    XCTAssertEqual(archive.statistics(of: nora).hits, 1)

    // The bet of a finalized round was corrected.
    let corrected = try source(name: "Second", created: 200, bet: 1)
    second.json = corrected.json
    await archive.update(from: [second, first])
    XCTAssertEqual(archive.statistics(of: nora).hits, 2)

    await archive.update(from: [first])
    XCTAssertEqual(archive.statistics(of: nora).rounds, 1)
  }

  func testGamesWithTheComputerDoNotCount() async throws {
    var source = try source(name: "Solo", created: 100, bet: 1)
    var game = try GameCodec.decode(source.json)
    game.players[1].isComputer = true
    source.json = try GameCodec.encode(game)
    let archive = GameArchive()
    await archive.update(from: [source])
    XCTAssertEqual(archive.entries.map(\.name), ["Solo"])
    XCTAssertEqual(archive.statistics(of: nora).rounds, 0)
  }

  func testAnUnreadableGameStaysInTheList() async throws {
    let broken = GameArchive.Source(
      id: UUID(),
      name: "Broken",
      createdAt: .distantPast,
      updatedAt: .distantPast,
      json: Data("{}".utf8)
    )
    let archive = GameArchive()
    await archive.update(from: [broken])
    XCTAssertEqual(archive.entries.map(\.name), ["Broken"])
    XCTAssertNil(archive.entries.first?.game)
    XCTAssertTrue(archive.gamesByAge.isEmpty)
  }
}
