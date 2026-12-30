import Foundation
import SwiftData
import XCTest
@testable import WizardApp
@testable import WizardCardPlay
@testable import WizardDomain
@testable import WizardNet

/// Cards on the phones in the app layer: hosting, storing, resuming and the guest's table, with in-memory transports.
@MainActor
final class CardTableTests: XCTestCase {
  private final class Transports {
    var hosts: [MockHostTransport] = []
  }

  private var defaults: UserDefaults!
  private var suiteName = ""

  override func setUp() async throws {
    suiteName = "CardTableTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suiteName)
  }

  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: GameSnapshotEntity.self, CardTableEntity.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
  }

  private func makeCoordinator(_ transports: Transports) -> MultiplayerCoordinator {
    MultiplayerCoordinator(
      defaults: defaults,
      transportFactory: MultiplayerTransportFactory(
        makeHostTransport: { _ in
          let transport = MockHostTransport()
          transports.hosts.append(transport)
          return transport
        },
        makeGuestTransport: { _ in MockGuestTransport(host: transports.hosts.last ?? MockHostTransport()) }
      ),
      timing: SessionTiming(pingInterval: 3600, silenceTimeout: 3600, reconnectDelays: [0.05]),
      computerPace: { _, _ in .zero },
      makeSessionCode: { "ABCD12" }
    )
  }

  /// One person ("Nora") and computers, already started.
  private func soloGame(players count: Int, in context: ModelContext) throws -> Game {
    var players = [Player(id: UUID(), name: "Nora")]
    while players.count < count {
      players.append(Player(id: UUID(), name: ComputerNames.next(notIn: players), isComputer: true))
    }
    let store = GameStore(modelContext: context)
    store.createGame(name: "Solo", mode: .cardPlay, players: players, rules: GameRules())
    store.apply(.startNewGame(startingDealer: players[0].id))
    return try XCTUnwrap(store.currentGame)
  }

  private func savedGame(_ id: UUID, in container: ModelContainer) -> Game? {
    let store = GameStore(modelContext: ModelContext(container))
    store.loadGame(id: id)
    return store.currentGame
  }

  /// Plays the own seat (and deals for the others) until `isDone`.
  private func play(
    _ table: any CardTablePlaying, timeout: TimeInterval = 20, until isDone: (SeatView) -> Bool,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let deadline = Date().addingTimeInterval(timeout)
    while !isDone(table.view) {
      guard Date() < deadline else {
        return XCTFail("stuck at \(table.view.stage)", file: file, line: line)
      }
      if let action = HeuristicAgent().action(for: table.view), table.isReady {
        table.send(action)
        XCTAssertNil(table.refusal, file: file, line: line)
      } else if case .readyToDeal = table.view.stage, let hosting = table.hosting {
        hosting.dealForDealer()
      } else {
        RunLoop.main.run(until: Date().addingTimeInterval(0.002))
      }
    }
  }

  // MARK: - Solo

  func testSoloTableNeedsNoNetworkAndWritesTheScoreSheet() throws {
    let container = try makeContainer()
    let context = ModelContext(container)
    let transports = Transports()
    let coordinator = makeCoordinator(transports)
    let game = try soloGame(players: 3, in: context)

    try coordinator.startHosting(
      gameID: game.id, modelContext: context, hostPlayerId: game.players[0].id, hostDisplayName: ""
    )
    XCTAssertTrue(transports.hosts.isEmpty, "nothing is announced in the network")
    XCTAssertTrue(coordinator.isSoloTable(gameID: game.id))
    let table = try XCTUnwrap(coordinator.cardTable(for: game.id))
    XCTAssertEqual(table.view.options, .deal)

    play(table) { $0.game.rounds.count == 3 }
    let saved = try XCTUnwrap(savedGame(game.id, in: container))
    XCTAssertEqual(saved.mode, .cardPlay)
    XCTAssertEqual(saved.players.map(\.name), game.players.map(\.name))
    XCTAssertEqual(saved.rounds.map(\.isFinalized), [true, true, false])
    XCTAssertEqual(saved.rounds[1].entries.values.compactMap(\.got).reduce(0, +), 2)
  }

  func testAFinishedSoloGameEndsItsSessionAndLeavesNoCards() throws {
    let container = try makeContainer()
    let context = ModelContext(container)
    let coordinator = makeCoordinator(Transports())
    let game = try soloGame(players: 6, in: context)
    try coordinator.startHosting(
      gameID: game.id, modelContext: context, hostPlayerId: game.players[0].id, hostDisplayName: ""
    )
    let table = try XCTUnwrap(coordinator.cardTable(for: game.id))
    XCTAssertNotNil(CardTableStorage(modelContext: context).record(gameID: game.id))

    play(table, timeout: 60) { $0.stage == .finished }
    XCTAssertFalse(coordinator.isHosting(gameID: game.id))
    XCTAssertNil(coordinator.cardTable(for: game.id))
    XCTAssertEqual(table.view.game.isFinished, true, "the screen still shows the last round")
    XCTAssertEqual(savedGame(game.id, in: container)?.isFinished, true)
    XCTAssertNil(CardTableStorage(modelContext: context).record(gameID: game.id))
  }

  func testTheAppCanQuitInTheMiddleOfATrick() throws {
    let container = try makeContainer()
    let context = ModelContext(container)
    let coordinator = makeCoordinator(Transports())
    let game = try soloGame(players: 3, in: context)
    try coordinator.startHosting(
      gameID: game.id, modelContext: context, hostPlayerId: game.players[0].id, hostDisplayName: ""
    )
    let table = try XCTUnwrap(coordinator.cardTable(for: game.id))
    play(table) { view in
      guard view.roundIndex == 2, case .play = view.options else { return false }
      return view.trick?.plays.isEmpty == false
    }
    let before = table.view

    let relaunched = makeCoordinator(Transports())
    try relaunched.startHosting(
      gameID: game.id, modelContext: ModelContext(container), hostPlayerId: game.players[0].id, hostDisplayName: ""
    )
    let resumed = try XCTUnwrap(relaunched.cardTable(for: game.id))
    XCTAssertEqual(resumed.view, before, "same hand, same trick, same bets")
    play(resumed) { $0.roundIndex == 3 }
  }

  func testAnotherGameMayStartWhileASoloTableIsOpen() throws {
    let context = ModelContext(try makeContainer())
    let coordinator = makeCoordinator(Transports())
    let first = try soloGame(players: 3, in: context)
    let second = try soloGame(players: 4, in: context)
    try coordinator.startHosting(
      gameID: first.id, modelContext: context, hostPlayerId: first.players[0].id, hostDisplayName: ""
    )
    try coordinator.startHosting(
      gameID: second.id, modelContext: context, hostPlayerId: second.players[0].id, hostDisplayName: ""
    )
    XCTAssertEqual(coordinator.activeHostedGameID, second.id)
    XCTAssertNotNil(CardTableStorage(modelContext: context).record(gameID: first.id), "it goes on later")
  }

  func testDeletingTheCardsOfAGame() throws {
    let context = ModelContext(try makeContainer())
    let storage = CardTableStorage(modelContext: context)
    let game = UUID(), seat = UUID()
    storage.save(.init(deal: nil, hostSeat: seat), gameID: game)
    storage.save(.init(deal: nil, hostSeat: seat), gameID: UUID())
    XCTAssertEqual(storage.record(gameID: game), .init(deal: nil, hostSeat: seat))
    storage.delete(gameID: game)
    XCTAssertNil(storage.record(gameID: game))
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<CardTableEntity>()), 1)
  }

  // MARK: - With a guest

  func testHostAndGuestPlayAtOneTable() throws {
    let context = ModelContext(try makeContainer())
    let transports = Transports()
    let coordinator = makeCoordinator(transports)
    let store = GameStore(modelContext: context)
    let players = (1...3).map {
      Player(id: UUID(), name: PlayerNaming.placeholderName(playerNumber: $0, languageCode: "en"))
    }
    store.createGame(name: "Friday", mode: .cardPlay, players: players, rules: GameRules())
    let game = try XCTUnwrap(store.currentGame)

    let lobby = try coordinator.startHosting(
      gameID: game.id, modelContext: context, hostPlayerId: players[0].id, hostDisplayName: "Hanna"
    )
    XCTAssertEqual(lobby.mode, .cardPlay)
    XCTAssertNil(coordinator.cardTable(for: game.id), "still in the lobby")
    XCTAssertThrowsError(
      try coordinator.startHostedGame(gameID: game.id, startingDealerId: players[0].id, rules: GameRules())
    ) {
      XCTAssertEqual($0 as? HostSessionError, .openSeats)
    }

    let guest = coordinator.connectGuest(serviceName: "ABCD12-Friday", sessionCode: "ABCD12")
    var sessionID: UUID?
    let claimed = expectation(description: "claimed")
    guest.onJoinLobby = { _ in try? guest.claimPlayer(playerId: players[1].id, displayName: "Bob") }
    guest.onSlotClaimed = {
      sessionID = coordinator.registerJoinedGuest(
        guest, playerId: guest.playerId!, setupPlayers: guest.setupPlayers, serviceName: "ABCD12-Friday"
      )
      claimed.fulfill()
    }
    try guest.connect()
    wait(for: [claimed], timeout: 2)
    try coordinator.setComputerSeat(gameID: game.id, playerId: players[2].id, true)
    XCTAssertEqual(coordinator.hostLobbyState?.slots.last?.isComputer, true)
    try coordinator.startHostedGame(gameID: game.id, startingDealerId: players[0].id, rules: GameRules())

    let hostTable = try XCTUnwrap(coordinator.cardTable(for: game.id))
    XCTAssertFalse(coordinator.isSoloTable(gameID: game.id))
    let guestID = try XCTUnwrap(sessionID)
    let deadline = Date().addingTimeInterval(2)
    while coordinator.cardTable(for: guestID) == nil, Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    let guestTable = try XCTUnwrap(coordinator.cardTable(for: guestID))
    XCTAssertNil(guestTable.hosting, "only the host keeps the table going")
    XCTAssertEqual(guestTable.view.seat, players[1].id)

    play(hostTable) { view in
      if case .bidding(let waiting) = view.stage { return waiting.contains(players[1].id) }
      return false
    }
    play(guestTable) { view in
      if case .bidding = view.stage { return view.options != .nothing }
      return false
    }
    XCTAssertNotEqual(guestTable.view.hand, hostTable.view.hand)

    // The host refuses a card while the table waits for bets, and the guest reads why.
    let card = try XCTUnwrap(guestTable.view.hand.first)
    guestTable.send(.play(card))
    XCTAssertFalse(guestTable.isReady, "waiting for the answer")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    XCTAssertTrue(guestTable.isReady)
    XCTAssertNotNil(guestTable.refusal)
    guestTable.send(try XCTUnwrap(HeuristicAgent().action(for: guestTable.view)))
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    XCTAssertNil(guestTable.refusal)
    XCTAssertEqual(hostTable.view.seats[players[1].id]?.hasBet, true)
  }

  // MARK: - Screen logic

  func testAFinishedTrickStaysForAMoment() async throws {
    let players = (0..<3).map { Player(id: UUID(), name: "P\($0)") }
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players, rules: GameRules())
    try game.apply(.startNewGame(startingDealer: players[0].id))
    var table = try CardTable(game: game)
    let shown = expectation(description: "trick shown")
    let (gate, open) = AsyncStream<Void>.makeStream()
    let presenter = TrickPresenter {
      shown.fulfill()
      for await _ in gate { return }
    }
    let me = players[0].id
    presenter.update(table.view(for: me))
    while case .bidding = table.stage { try step(&table) }
    while table.deal?.completedTricks.isEmpty ?? true {
      XCTAssertNil(presenter.finishedTrick)
      try step(&table)
      presenter.update(table.view(for: me))
    }
    XCTAssertEqual(presenter.finishedTrick, table.view(for: me).lastTrick)
    await fulfillment(of: [shown], timeout: 2)
    open.yield()
    for _ in 0..<200 where presenter.finishedTrick != nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertNil(presenter.finishedTrick)
    presenter.update(table.view(for: me))
    XCTAssertNil(presenter.finishedTrick, "shown once")

    let late = TrickPresenter {}
    late.update(table.view(for: me))
    XCTAssertNil(late.finishedTrick, "it was over before the screen opened")
  }

  private func step(_ table: inout CardTable) throws {
    let seat = try XCTUnwrap(table.stage.waitingFor.first)
    let action = try XCTUnwrap(HeuristicAgent().action(for: table.view(for: seat)))
    try table.apply(action, by: seat, shuffler: SystemShuffler())
  }

  func testOnlyPossiblePicksBecomeMoves() {
    let red = PlayingCard.number(.red, 7), blue = PlayingCard.number(.blue, 2)
    var selection = TableSelection()
    XCTAssertNil(selection.action(for: .play([red])))
    selection.handCard = blue
    XCTAssertNil(selection.action(for: .play([red])), "has to follow suit")
    selection.handCard = red
    XCTAssertEqual(selection.action(for: .play([red])), .play(red))
    XCTAssertEqual(selection.action(for: .pass([red])), .pass(red))
    XCTAssertNil(selection.action(for: .exchange(give: [red], take: [blue])))
    selection.trickCard = blue
    XCTAssertEqual(selection.action(for: .exchange(give: [red], take: [blue])), .exchange(give: red, take: blue))
    selection.bet = 2
    XCTAssertNil(selection.action(for: .bet([0, 1])))
    XCTAssertEqual(selection.action(for: .bet([0, 1, 2])), .bet(2))
    XCTAssertNil(selection.action(for: .nothing))
  }
}
