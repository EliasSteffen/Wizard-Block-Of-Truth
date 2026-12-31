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
      computerPace: .init(patience: .seconds(3600)) { _ in .zero },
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

  /// Plays the own seat until `isDone`. The rest happens by itself.
  private func play(
    _ table: any CardTablePlaying, timeout: TimeInterval = 20, until isDone: (SeatView) -> Bool,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let deadline = Date().addingTimeInterval(timeout)
    while !isDone(table.view) {
      guard Date() < deadline else {
        return XCTFail("stuck at \(table.view.stage)", file: file, line: line)
      }
      if table.view.options != .deal, let action = HeuristicAgent().action(for: table.view), table.isReady {
        table.send(action)
        XCTAssertNil(table.refusal, file: file, line: line)
      } else {
        RunLoop.main.run(until: Date().addingTimeInterval(0.002))
      }
    }
  }

  private func drain() {
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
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

    // The cards are dealt by themselves, but nobody bets while the open screen has something to show.
    table.screenDidChange(isOpen: true)
    drain()
    XCTAssertEqual(table.view.hand.count, 1)
    XCTAssertFalse(table.view.seats.values.contains(where: \.hasBet))
    table.screenDidShow(table.view)
    drain()
    if table.view.stage.isBidding {
      // Otherwise a Wizard is turned up and Nora picks the trump first.
      XCTAssertTrue(table.view.seats.values.contains(where: \.hasBet))
    }
    table.screenDidChange(isOpen: false)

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
      // Whoever leads every trick of a round never comes second, so this may take until a later one.
      guard view.roundIndex >= 2, case .play = view.options else { return false }
      return view.trick?.plays.isEmpty == false
    }
    let before = table.view

    let relaunched = makeCoordinator(Transports())
    try relaunched.startHosting(
      gameID: game.id, modelContext: ModelContext(container), hostPlayerId: game.players[0].id, hostDisplayName: ""
    )
    let resumed = try XCTUnwrap(relaunched.cardTable(for: game.id))
    XCTAssertEqual(resumed.view, before, "same hand, same trick, same bets")
    play(resumed) { $0.roundIndex > before.roundIndex }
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

  private func makeTable(
    players count: Int = 3, rules: GameRules = GameRules()
  ) throws -> (table: CardTable, me: UUID) {
    let players = (0..<count).map { Player(id: UUID(), name: "P\($0)") }
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    return (try CardTable(game: game), players[0].id)
  }

  /// Lets the presenter take one step at a time and notes which ones it took.
  @MainActor
  private final class Stepper {
    private(set) var beats: [TrickPresenter.Beat] = []
    private var waiting: CheckedContinuation<Void, Never>?

    func pause(_ beat: TrickPresenter.Beat) async {
      beats.append(beat)
      await withCheckedContinuation { waiting = $0 }
    }

    func forget() { beats = [] }

    /// Ends the current pause and waits for what the presenter does next.
    func next(_ presenter: TrickPresenter) async throws {
      for _ in 0..<400 where waiting == nil { try await Task.sleep(for: .milliseconds(5)) }
      let before = (presenter.scene, beats.count)
      try XCTUnwrap(waiting).resume()
      waiting = nil
      for _ in 0..<40 where presenter.scene == before.0 && beats.count == before.1 {
        try await Task.sleep(for: .milliseconds(5))
      }
    }
  }

  func testANewRoundIsShuffledAndDealt() async throws {
    let (start, me) = try makeTable()
    var table = start
    let stepper = Stepper()
    let presenter = TrickPresenter { await stepper.pause($0) }
    presenter.update(table.view(for: me))
    try step(&table)
    let view = table.view(for: me)
    let first = try XCTUnwrap(view.stage.waitingFor.first)
    func held() -> [Int] { [first, me].map { presenter.heldCards(of: $0, in: view) } }
    XCTAssertTrue(presenter.isBehind(view), "even before the update")
    presenter.update(view)
    XCTAssertNil(try XCTUnwrap(presenter.dealing(in: view)).packets, "first the deck is shuffled")
    XCTAssertEqual(held(), [0, 0])
    try await stepper.next(presenter)
    XCTAssertEqual(held(), [1, 0], "whoever is after the dealer gets the first card")
    for _ in 0..<2 { try await stepper.next(presenter) }
    XCTAssertEqual(held(), [1, 1])
    try await stepper.next(presenter)
    XCTAssertNil(presenter.dealing(in: view))
    XCTAssertFalse(presenter.isBehind(view))
    XCTAssertEqual(stepper.beats, [.shuffling, .packet(of: 3), .packet(of: 3), .packet(of: 3)])

    let late = TrickPresenter { _ in }
    late.update(view)
    XCTAssertFalse(late.isBehind(view), "it was dealt before the screen opened")
    XCTAssertEqual(late.heldCards(of: me, in: view), 1)
  }

  func testATapSkipsWhatIsBeingShown() async throws {
    let (start, me) = try makeTable()
    var table = start
    let stepper = Stepper()
    let presenter = TrickPresenter { await stepper.pause($0) }
    presenter.update(table.view(for: me))
    presenter.skip()
    try step(&table)
    presenter.update(table.view(for: me))
    presenter.skip()
    XCTAssertFalse(presenter.isBehind(table.view(for: me)), "everyone has their cards")
    XCTAssertNil(presenter.dealing(in: table.view(for: me)))

    while table.stage.isBeforeFirstTrick { try step(&table) }
    presenter.update(table.view(for: me))
    while table.deal?.completedTricks.isEmpty ?? true { try step(&table) }
    let view = table.view(for: me)
    presenter.update(view)
    XCTAssertEqual(presenter.scene?.trick.plays.count, 1)
    presenter.skip()
    XCTAssertEqual(presenter.scene?.result, view.lastTrick, "who gets the trick is shown in any case")
    XCTAssertTrue(presenter.isBehind(view))
    presenter.skip()
    XCTAssertFalse(presenter.isBehind(view))
    XCTAssertNil(presenter.scene)
    XCTAssertEqual(presenter.wonTricks(of: try XCTUnwrap(view.lastTrick?.winner), in: view), 1)
  }

  func testLargeHandsAreDealtInPackets() {
    let seats = (0..<3).map { _ in UUID() }
    var dealing = TrickPresenter.Dealing(seats: seats, handSize: 12)
    XCTAssertEqual(dealing.packetCount, 12)
    dealing.packets = 4
    XCTAssertEqual(seats.map(dealing.cards), [6, 3, 3])
    dealing.packets = dealing.packetCount
    XCTAssertEqual(seats.map(dealing.cards), [12, 12, 12])
  }

  func testEveryCardOfATrickGetsItsMoment() async throws {
    let (start, me) = try makeTable()
    var table = start
    let stepper = Stepper()
    let presenter = TrickPresenter { await stepper.pause($0) }
    presenter.update(table.view(for: me))
    while case .readyToDeal = table.stage { try step(&table) }
    while table.stage.isBeforeFirstTrick { try step(&table) }
    presenter.update(table.view(for: me))
    for _ in 0..<4 { try await stepper.next(presenter) }
    stepper.forget()
    XCTAssertEqual(presenter.scene?.trick.plays, [], "the table is ready for cards")
    XCTAssertFalse(presenter.isBehind(table.view(for: me)))

    // All cards arrive at once, as after a bad connection.
    while table.deal?.completedTricks.isEmpty ?? true { try step(&table) }
    let view = table.view(for: me)
    let last = try XCTUnwrap(view.lastTrick)
    let winner = try XCTUnwrap(last.winner)
    XCTAssertTrue(presenter.isBehind(view), "even before the update")
    presenter.update(view)
    for count in 1...3 {
      XCTAssertEqual(presenter.scene?.trick, last.trick.prefix(count))
      XCTAssertNil(presenter.scene?.result)
      XCTAssertTrue(presenter.isBehind(view))
      XCTAssertEqual(presenter.wonTricks(of: winner, in: view), 0, "nothing is given away")
      let held = view.game.players.reduce(0) { $0 + presenter.heldCards(of: $1.id, in: view) }
      XCTAssertEqual(held, 3 - count, "a card stays in the hand until it is shown")
      try await stepper.next(presenter)
    }
    XCTAssertEqual(presenter.scene?.result, last)
    XCTAssertEqual(presenter.scene?.isGathered, false)
    try await stepper.next(presenter)
    XCTAssertEqual(presenter.scene?.isGathered, true)
    XCTAssertEqual(presenter.wonTricks(of: winner, in: view), 0, "the trick is still in the middle")
    try await stepper.next(presenter)
    XCTAssertEqual(presenter.scene?.trick.plays, [], "the cards go to the winner")
    XCTAssertEqual(presenter.wonTricks(of: winner, in: view), 1)
    XCTAssertTrue(presenter.isBehind(view))
    try await stepper.next(presenter)
    XCTAssertFalse(presenter.isBehind(view))
    XCTAssertNil(presenter.scene, "the round had only one trick")
    XCTAssertEqual(stepper.beats, [.card, .card, .card, .result, .gathering, .collecting])
    presenter.update(view)
    XCTAssertFalse(presenter.isBehind(view), "shown once")

    let late = TrickPresenter { _ in }
    XCTAssertFalse(late.isBehind(view))
    late.update(view)
    XCTAssertFalse(late.isBehind(view), "it was over before the screen opened")
    XCTAssertEqual(late.wonTricks(of: winner, in: view), 1)
  }

  func testAForesightTrickIsNotShownAllAtOnce() async throws {
    let (start, me) = try makeTable(rules: GameRules(foresight: true))
    var table = start
    let stepper = Stepper()
    let presenter = TrickPresenter { await stepper.pause($0) }
    presenter.update(table.view(for: me))
    try step(&table)
    presenter.update(table.view(for: me))
    for _ in 0..<4 { try await stepper.next(presenter) }
    stepper.forget()
    // The table plays the only trick by itself after the last bet.
    while table.deal?.completedTricks.isEmpty ?? true {
      try step(&table)
      presenter.update(table.view(for: me))
    }
    XCTAssertEqual(presenter.scene?.trick.plays.count, 1)
    for _ in 0..<6 { try await stepper.next(presenter) }
    XCTAssertEqual(stepper.beats, [.card, .card, .card, .result, .gathering, .collecting])
  }

  /// Whole rounds with every special card: the screen always catches up and keeps a trick as long as it is needed.
  func testTheScreenCatchesUpWithEveryMove() async throws {
    for _ in 0..<5 {
      let (start, me) = try makeTable(players: 4, rules: GameRules(specialCards: SpecialCard.edition30))
      var table = start
      let presenter = TrickPresenter { _ in }
      presenter.update(table.view(for: me))
      while table.game.currentRoundIndex < 6 {
        try step(&table)
        let view = table.view(for: me)
        presenter.update(view)
        for _ in 0..<400 where presenter.isBehind(view) { await Task.yield() }
        XCTAssertFalse(presenter.isBehind(view))
        if view.stage.isAfterTrick {
          XCTAssertEqual(presenter.scene?.result?.trick, view.lastTrick?.trick, "\(view.stage)")
        } else {
          XCTAssertEqual(presenter.scene?.trick, view.trick)
          XCTAssertNil(presenter.scene?.result)
        }
        for player in table.game.players {
          XCTAssertEqual(presenter.heldCards(of: player.id, in: view), view.seats[player.id]?.cardCount)
          let isOnTheTable = view.stage.isAfterTrick && view.lastTrick?.winner == player.id
          XCTAssertEqual(
            presenter.wonTricks(of: player.id, in: view) + (isOnTheTable ? 1 : 0), view.seats[player.id]?.wonTricks
          )
        }
      }
    }
  }

  private func step(_ table: inout CardTable) throws {
    let seat = try XCTUnwrap(table.stage.waitingFor.first)
    let action = try XCTUnwrap(HeuristicAgent().action(for: table.view(for: seat)))
    try table.apply(action, by: seat, shuffler: SystemShuffler())
  }

  func testEveryoneAndTheirCardsFitAroundTheTable() {
    let phones: [(CGSize, Bool)] = [
      (CGSize(width: 343, height: 280), true), (CGSize(width: 343, height: 330), true),
      (CGSize(width: 361, height: 340), false), (CGSize(width: 361, height: 377), false),
      (CGSize(width: 408, height: 440), false), (CGSize(width: 460, height: 440), false),
      (CGSize(width: 361, height: 480), false), (CGSize(width: 460, height: 480), false),
    ]
    for (size, isCompact) in phones {
      for count in 2...6 {
        let place = "\(count) players on \(size)"
        let ring = TableRing(size: size, count: count, isCompact: isCompact)
        XCTAssertGreaterThanOrEqual(ring.cardWidth, 36, "\(place): \(ring.cardWidth)")
        XCTAssertLessThan(ring.seats[1].x, size.width / 2 + 1, "play goes clockwise, so the next one sits on the left")

        let seats = ring.seats.map {
          CGRect(
            x: $0.x - ring.seatSize.width / 2, y: $0.y - ring.seatSize.height / 2,
            width: ring.seatSize.width, height: ring.seatSize.height
          )
        }
        let cards = ring.cards.map {
          // As high as a card looks on the tilted table.
          let height = ring.cardWidth * TableRing.cardRatio * cos(TableRing.tableTilt * .pi / 180)
          return CGRect(
            x: ring.center.x + $0.offset.width - ring.cardWidth / 2, y: ring.center.y + $0.offset.height - height / 2,
            width: ring.cardWidth, height: height
          )
        }
        let corners = ring.tableCorners()
        for card in cards {
          XCTAssertGreaterThan(card.minY, corners[0].y, "\(place): on the table")
          XCTAssertLessThan(card.maxY, corners[3].y + 8, "\(place): on the table")
          XCTAssertGreaterThan(card.minX, corners[3].x, "\(place): on the table")
        }
        for (index, seat) in seats.enumerated() {
          XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(seat), place)
          for other in seats.dropFirst(index + 1) { XCTAssertFalse(seat.intersects(other), place) }
          for card in cards { XCTAssertFalse(seat.insetBy(dx: 1, dy: 1).intersects(card), place) }
        }
        if count == 6 {
          let step = ring.cardWidth * 0.2
          XCTAssertGreaterThan(cards[0].midY - cards[1].midY, step, "\(place): the middle card is closer to its player")
          XCTAssertGreaterThan(cards[2].midY - cards[3].midY, step, "\(place): the middle card is closer to its player")
        }
        // The upper left corners stay readable, whichever card lies on top.
        for (index, card) in cards.enumerated() {
          let corner = CGRect(
            x: card.minX, y: card.minY + ring.cardWidth * 0.06, width: ring.cardWidth * 0.5, height: ring.cardWidth * 0.33
          )
          for (other, cover) in cards.enumerated() where other != index {
            let hidden = corner.intersection(cover)
            let share = hidden.isNull ? 0 : hidden.width * hidden.height / (corner.width * corner.height)
            XCTAssertLessThan(share, 0.3, "\(place): card \(other) covers card \(index)")
          }
        }
      }
    }
  }

  func testAHandIsHeldAsAFan() {
    let card = CGSize(width: 62, height: 90)
    for count in 1...10 {
      let fan = CardFan(count: count, card: card, maxWidth: 343, lean: 6, spread: 30)
      XCTAssertEqual(fan.centers.count, count)
      XCTAssertLessThanOrEqual(fan.size.width, 343.5)
      XCTAssertLessThan(fan.size.height, 125)
      for (left, right) in zip(fan.centers, fan.centers.dropFirst()) {
        XCTAssertGreaterThan(right.x - left.x, 24, "\(count) cards: the value in the corner stays in sight")
      }
      XCTAssertEqual(fan.centers.map(\.x).reduce(0, +) / CGFloat(count), fan.size.width / 2, accuracy: 0.01)
    }
    XCTAssertEqual(CardFan(count: 0, card: card, maxWidth: 343, lean: 6, spread: 30).size, .zero)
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
    XCTAssertNil(selection.action(for: .nothing))
  }

  func testACardPickedEarlyStaysPickedIfItMayBePlayed() throws {
    let (start, me) = try makeTable()
    var table = start
    try step(&table)
    let card = try XCTUnwrap(table.view(for: me).hand.first)
    let picked = TableSelection(handCard: card, trickCard: card)
    XCTAssertEqual(picked.carried(to: table.view(for: me)), TableSelection(handCard: card))
    while table.view(for: me).options != .play([card]) { try step(&table) }
    XCTAssertEqual(picked.carried(to: table.view(for: me)).action(for: .play([card])), .play(card))
    try step(&table)
    XCTAssertEqual(picked.carried(to: table.view(for: me)), TableSelection(), "it has left the hand")
  }

  func testTheOwnSeatIsCalledYou() throws {
    let (table, me) = try makeTable()
    let view = table.view(for: me)
    XCTAssertEqual(view.game.players.map { TableTexts.label(of: $0, in: view) }, ["You", "P1", "P2"])
  }

  func testEveryCardSaysWhatItIs() {
    let deck = Deck.cards(with: SpecialCard.edition30)
    for card in deck {
      XCTAssertFalse(TableTexts.name(of: card).isEmpty)
      XCTAssertFalse(TableTexts.explanation(of: card).isEmpty)
    }
    XCTAssertEqual(TableTexts.index(of: .number(.red, 13)), "13")
    XCTAssertEqual(TableTexts.index(of: .special(.cloud)), "9¾")
    for card in deck where card.number == nil && card != .special(.cloud) && card != .special(.juggler) {
      XCTAssertEqual(TableTexts.index(of: card), String(TableTexts.name(of: card).prefix(1)))
    }
  }

  /// The given cards on top of the deck.
  private struct StackedDeck: DeckShuffling {
    let top: [PlayingCard]

    func shuffled(_ deck: [PlayingCard]) -> [PlayingCard] { top + deck.filter { !top.contains($0) } }
  }

  func testTheTableSaysWhoPickedTheTrump() throws {
    let (start, me) = try makeTable(rules: GameRules(specialCards: [.werewolf]))
    let owner = start.game.players[1].id
    // The one after the dealer gets the Werewolf, Green 5 is turned up.
    let deck = StackedDeck(top: [.special(.werewolf), .number(.red, 1), .number(.red, 2), .number(.green, 5)])
    var dealt = start
    try dealt.apply(.deal, by: me, shuffler: deck)
    let swap = "P1 swapped the Werewolf for Green 5."
    XCTAssertEqual(TableTexts.trumpNote(for: dealt.view(for: me)), "\(swap) P1 picks the trump suit.")
    XCTAssertEqual(TableTexts.trumpNote(for: dealt.view(for: owner)), "You swapped the Werewolf for Green 5.")
    XCTAssertEqual(dealt.view(for: me).beginner, owner)

    for (trump, news) in [(Trump.blue, "P1 picked Blue as trump."), (.noTrump, "P1 picked no trump.")] {
      var table = dealt
      try table.apply(.chooseTrump(trump), by: owner, shuffler: deck)
      XCTAssertEqual(TableTexts.trumpNote(for: table.view(for: me)), "\(swap) \(news)")
    }
  }

  func testTheTableSaysWhatTheCloudChanged() throws {
    var (table, me) = try makeTable(rules: GameRules(specialCards: [.cloud]))
    let ids = table.game.players.map(\.id)
    let deck = StackedDeck(top: [.special(.cloud), .number(.blue, 1), .number(.blue, 2), .number(.green, 5)])
    try table.apply(.deal, by: me, shuffler: deck)
    while case .bidding(let waiting) = table.stage { try table.apply(.bet(0), by: waiting[0], shuffler: deck) }
    try table.apply(.play(.special(.cloud)), by: ids[1], shuffler: deck)
    try table.apply(.declare(.suit(.blue)), by: ids[1], shuffler: deck)
    try table.apply(.play(.number(.blue, 1)), by: ids[2], shuffler: deck)
    try table.apply(.play(.number(.blue, 2)), by: me, shuffler: deck)
    XCTAssertEqual(table.stage, .changingBet(ids[1]))
    XCTAssertNil(TableTexts.cloudNote(for: table.view(for: me)))
    try table.apply(.changeBet(1), by: ids[1], shuffler: deck)
    XCTAssertEqual(TableTexts.cloudNote(for: table.view(for: me)), "Cloud: P1 now bets 1 instead of 0.")
    XCTAssertNil(TableTexts.cloudNote(for: table.view(for: ids[1])), "They know what they did.")
  }
}
