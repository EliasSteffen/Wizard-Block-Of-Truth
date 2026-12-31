import Foundation
import WizardCardPlay
import WizardDomain
import XCTest
@testable import WizardNet

/// Card tables over in-memory transports: a host phone, guest phones and computer seats.
@MainActor
final class CardTableSessionTests: XCTestCase {
  private struct Phones {
    let session: HostSessionService
    let authority: CardTableAuthority
    let transport: MockHostTransport
    let players: [Player]
    @MainActor var game: Game { session.game }
  }

  private func makeHost(
    _ names: [String] = ["Ann", "Player 2", "Player 3"], computerSeats: Set<Int> = [],
    timing: SessionTiming = NetTestSupport.quietTiming, clock: @escaping () -> Date = { Date() }
  ) throws -> Phones {
    var players = NetTestSupport.players(names)
    for index in computerSeats {
      players[index].isComputer = true
    }
    let game = try Game(id: UUID(), name: "Cards", mode: .cardPlay, players: players, rules: GameRules())
    let authority = CardTableAuthority(table: try CardTable(game: game))
    let transport = MockHostTransport()
    let session = HostSessionService(
      authority: authority, sessionCode: NetTestSupport.sessionCode, transport: transport,
      hostReservedPlayerId: players[0].id, timing: timing, clock: clock
    )
    try session.start()
    return Phones(session: session, authority: authority, transport: transport, players: players)
  }

  private func makeGuest(_ host: Phones, token: String? = nil) -> (GuestSessionService, MockGuestTransport) {
    let transport = MockGuestTransport(host: host.transport)
    let guest = GuestSessionService(
      sessionCode: NetTestSupport.sessionCode, guestToken: token, transport: transport, timing: NetTestSupport.quietTiming
    )
    return (guest, transport)
  }

  private func submit(_ action: SeatAction, at moment: TableMoment, as guest: GuestSessionService) throws
    -> GuestCommandOutcome? {
    let answered = expectation(description: "answered")
    var outcome: GuestCommandOutcome?
    guest.onCommandOutcome = { _, result in
      outcome = result
      answered.fulfill()
    }
    try guest.submit(.action(action, at: moment))
    wait(for: [answered], timeout: 2)
    return outcome
  }

  // MARK: - Joining

  func testAppsWithoutCardPlayAreTurnedAway() throws {
    let host = try makeHost()
    let transport = MockGuestTransport(host: host.transport)
    transport.onEvent = { _ in }
    try transport.connect()
    drainMainQueue()
    // What version 1.3 sends.
    try transport.send(WireEnvelope(payload: .hello(HelloMessage(sessionCode: NetTestSupport.sessionCode))))
    drainMainQueue()
    XCTAssertTrue(transport.receivedEnvelopes.contains { envelope in
      if case .joinRejected(let rejected) = envelope.payload { return rejected.code == .versionMismatch }
      return false
    })
    XCTAssertFalse(transport.isConnected)
  }

  func testScoreSheetsStillTakeThem() throws {
    let players = NetTestSupport.players(["Ann", "Player 2"])
    let transport = MockHostTransport()
    let session = HostSessionService(
      initialGame: try NetTestSupport.setupGame(players), sessionCode: NetTestSupport.sessionCode, transport: transport,
      hostReservedPlayerId: players[0].id, timing: NetTestSupport.quietTiming
    )
    try session.start()
    let guest = MockGuestTransport(host: transport)
    guest.onEvent = { _ in }
    try guest.connect()
    drainMainQueue()
    try guest.send(WireEnvelope(payload: .hello(HelloMessage(sessionCode: NetTestSupport.sessionCode))))
    drainMainQueue()
    XCTAssertTrue(guest.receivedEnvelopes.contains { if case .joinLobby = $0.payload { true } else { false } })
  }

  func testTheLobbySaysThatCardsAreDealt() throws {
    let host = try makeHost()
    let (guest, _) = makeGuest(host)
    try join(guest, seat: host.players[1].id, name: "Ben")
    XCTAssertEqual(guest.lobbyMode, .cardPlay)
  }

  func testComputerSeatsCannotBeTaken() throws {
    let host = try makeHost(computerSeats: [1])
    let (guest, _) = makeGuest(host)
    try join(guest, seat: nil, name: "Ben")
    XCTAssertEqual(guest.playerId, host.players[2].id)
    XCTAssertEqual(guest.lobbySlots.map(\.isClaimable), [false, false, false])
    XCTAssertEqual(try claimResult(guest, seat: host.players[1].id, name: "Ben"), .seatTaken)
  }

  func testTheHostGivesASeatToTheComputerAndTakesItBack() throws {
    let host = try makeHost()
    let seat = host.players[1].id
    try host.session.setComputerSeat(seat, name: "Merlin")
    XCTAssertEqual(host.game.players[1].name, "Merlin")
    XCTAssertEqual(host.session.lobbySlots[1].isComputer, true)
    XCTAssertThrowsError(try host.session.setComputerSeat(host.players[2].id, name: "Merlin"))
    XCTAssertThrowsError(try host.session.setComputerSeat(host.players[0].id, name: "Circe"), "The host sits there.")
    try host.session.setComputerSeat(seat, name: nil)
    XCTAssertEqual(host.game.players[1].name, "Player 2")
    XCTAssertTrue(host.session.lobbySlots[1].isClaimable)
  }

  func testNobodyMayBeMissingAtTheStart() throws {
    let host = try makeHost(computerSeats: [1])
    XCTAssertThrowsError(try host.session.startGame(startingDealer: host.players[0].id, rules: GameRules())) { error in
      XCTAssertEqual(error as? HostSessionError, .openSeats)
    }
    XCTAssertFalse(host.game.hasStarted)
  }

  // MARK: - Playing

  func testEveryoneGetsTheirOwnCards() throws {
    let host = try makeHost()
    let (ben, _) = makeGuest(host)
    let (cid, _) = makeGuest(host)
    try join(ben, seat: host.players[1].id, name: "Ben")
    try join(cid, seat: host.players[2].id, name: "Cid")
    try host.session.startGame(startingDealer: host.players[0].id, rules: GameRules())
    XCTAssertNil(host.session.submit(.action(.deal, at: host.authority.table.moment), from: host.players[0].id))
    drainMainQueue()

    for (guest, seat) in [(ben, host.players[1].id), (cid, host.players[2].id)] {
      let view = try XCTUnwrap(guest.table?.view)
      XCTAssertEqual(view, host.authority.table.view(for: seat))
      XCTAssertEqual(view.hand.count, 1)
      XCTAssertEqual(guest.game, view.game)
    }
    XCTAssertNotEqual(ben.table?.view.hand, cid.table?.view.hand)
    XCTAssertEqual(ben.table?.presence[host.players[2].id], .present)
  }

  func testMovesAreCheckedByTheHost() throws {
    let host = try makeHost(computerSeats: [2])
    let (ben, _) = makeGuest(host)
    try join(ben, seat: host.players[1].id, name: "Ben")
    try host.session.startGame(startingDealer: host.players[0].id, rules: GameRules())
    let start = host.authority.table.moment

    XCTAssertEqual(try submit(.deal, at: start, as: ben), .rejected(.notYourTurn))
    XCTAssertEqual(try submit(.deal, at: TableMoment(round: 3, trick: 0), as: ben), .rejected(.outdatedAction))
    XCTAssertEqual(
      try submit(.submitBet(playerId: host.players[1].id, roundIndex: 0, bet: 1), as: ben), .rejected(.notAuthorized),
      "Nobody writes on the score sheet of a card table."
    )
    XCTAssertEqual(host.session.applyHostCommand(.setTrump(roundIndex: 0, trump: .red)) as? HostSessionError, .unauthorizedCommand)

    host.session.submit(.action(.deal, at: start), from: host.players[0].id)
    if case .choosingTrump = host.authority.table.stage {
      host.session.submit(.action(.chooseTrump(.red), at: start), from: host.players[0].id)
    }
    XCTAssertEqual(try submit(.bet(5), at: start, as: ben), .rejected(.invalidValue))
    XCTAssertEqual(try submit(.bet(1), at: start, as: ben), .accepted)
    XCTAssertEqual(try submit(.bet(1), at: start, as: ben), .rejected(.notYourTurn), "A double tap does no harm.")
    XCTAssertEqual(ben.game?.currentRound?.entries[host.players[1].id]?.bet, 1)
  }

  /// A whole game on three phones with one computer seat. Phones drop out and come back, taps arrive twice and too
  /// early, and in the end everyone has the same score sheet.
  func testAWholeGameWithABadConnection() throws {
    let host = try makeHost(["Ann", "Player 2", "Player 3", "Merlin"], computerSeats: [3])
    var guests: [UUID: (GuestSessionService, MockGuestTransport)] = [:]
    for (index, name) in [(1, "Ben"), (2, "Cid")] {
      let guest = makeGuest(host)
      try join(guest.0, seat: host.players[index].id, name: name)
      guests[host.players[index].id] = guest
    }
    var finalGames: [Game] = []
    for (guest, _) in guests.values {
      guest.onGameSnapshot = { game, _ in if game.isFinished { finalGames.append(game) } }
    }
    let rules = GameRules(length: .short(rounds: 6), specialCards: SpecialCard.edition30)
    try host.session.startGame(startingDealer: host.players[0].id, rules: rules)

    let agent = HeuristicAgent()
    var steps = 0
    while host.session.isActive {
      steps += 1
      guard steps < 2_000 else { return XCTFail("The game got stuck at \(host.authority.table.stage).") }
      let seat = try XCTUnwrap(host.authority.table.stage.waitingFor.first)
      guard let (guest, transport) = guests[seat] else {
        let view = host.authority.table.view(for: seat)
        let action = try XCTUnwrap(agent.action(for: view))
        XCTAssertNil(host.session.submit(.action(action, at: view.moment), from: seat))
        continue
      }
      if steps.isMultiple(of: 11) {
        transport.simulateConnectionLoss()
        drainMainQueue(seconds: 0.08)
      }
      let deadline = Date().addingTimeInterval(2)
      while guest.connectionState != .connected || guest.table?.view != host.authority.table.view(for: seat),
            Date() < deadline {
        drainMainQueue(seconds: 0.005)
      }
      let view = try XCTUnwrap(guest.table?.view)
      let action = try XCTUnwrap(agent.action(for: view), "\(view.stage)")
      try guest.submit(.action(action, at: view.moment))
      if steps.isMultiple(of: 5) { try guest.submit(.action(action, at: view.moment)) }
      drainMainQueue(seconds: 0.01)
    }
    drainMainQueue()
    XCTAssertTrue(host.game.isFinished)
    XCTAssertEqual(finalGames.count, 2)
    XCTAssertTrue(finalGames.allSatisfy { $0 == host.game })
    XCTAssertTrue(guests.values.allSatisfy { $0.0.connectionState == .ended(.gameFinished) })
  }

  func testSnapshotsStaySmall() throws {
    let players = NetTestSupport.players(["Ann", "Ben", "Cid", "Dora", "Emil", "Frida"])
    var table = try CardTable(
      game: Game(
        id: UUID(), name: "Cards", mode: .cardPlay, players: players,
        rules: GameRules(length: .classic, specialCards: SpecialCard.edition30)
      )
    )
    try table.start(dealer: players[0].id, rules: table.game.rules)
    let agent = HeuristicAgent()
    var largest = 0
    while table.stage != .finished {
      let seat = table.stage.waitingFor[0]
      let view = table.view(for: seat)
      let message = TableSnapshotMessage(revision: 1, table: TableSnapshot(view: view, presence: [:]))
      largest = max(largest, try FrameCodec.encode(WireEnvelope(payload: .tableSnapshot(message))).count)
      try table.apply(XCTUnwrap(agent.action(for: view)), by: seat, shuffler: SystemShuffler())
    }
    XCTAssertLessThan(largest, 32 * 1024)
  }

  // MARK: - Dropping out

  func testTheComputerStandsInUntilThePlayerIsBack() throws {
    let host = try makeHost(computerSeats: [2])
    let (ben, transport) = makeGuest(host)
    let seat = host.players[1].id
    try join(ben, seat: seat, name: "Ben")
    try host.session.startGame(startingDealer: host.players[0].id, rules: GameRules())
    drainMainQueue()

    host.session.setStandIn(for: seat, true)
    XCTAssertEqual(host.authority.seatsPlayedByComputer, [host.players[2].id], "Not while the phone is there.")

    transport.emitsConnectedOnConnect = false
    transport.simulateConnectionLoss()
    drainMainQueue()
    host.session.setStandIn(for: seat, true)
    XCTAssertEqual(host.authority.seatsPlayedByComputer, [seat, host.players[2].id])

    transport.emitsConnectedOnConnect = true
    transport.finishConnect()
    drainMainQueue(seconds: 0.15)
    XCTAssertEqual(ben.connectionState, .connected)
    XCTAssertEqual(host.authority.seatsPlayedByComputer, [host.players[2].id])
    XCTAssertEqual(ben.table?.presence[seat], .present)
  }

  func testOthersSeeWhoIsAway() throws {
    let host = try makeHost()
    let (ben, _) = makeGuest(host)
    let (cid, cidTransport) = makeGuest(host)
    try join(ben, seat: host.players[1].id, name: "Ben")
    try join(cid, seat: host.players[2].id, name: "Cid")
    try host.session.startGame(startingDealer: host.players[0].id, rules: GameRules())
    drainMainQueue()
    cidTransport.emitsConnectedOnConnect = false
    cidTransport.simulateConnectionLoss()
    drainMainQueue()
    XCTAssertEqual(ben.table?.presence[host.players[2].id], .away)
  }

  // MARK: - Autopilot

  func testTheAutopilotDealsAndPlaysItsSeats() throws {
    let host = try makeHost(["Ann", "Merlin", "Circe"], computerSeats: [1, 2])
    // Nobody says what Ann's phone shows, so this also covers phones that don't answer.
    let autopilot = SeatAutopilot(
      session: host.session, authority: host.authority, pace: .init(patience: .zero) { _ in .zero }
    )
    host.session.onGameSnapshot = { _, _ in autopilot.tableDidChange() }
    let me = host.players[0].id
    try host.session.startGame(startingDealer: me, rules: GameRules(length: .short(rounds: 3)))

    let agent = HeuristicAgent()
    var steps = 0
    while host.session.isActive, steps < 500 {
      steps += 1
      let view = host.authority.table.view(for: me)
      if view.stage.waitingFor.contains(me), view.options != .deal {
        host.session.submit(.action(try XCTUnwrap(agent.action(for: view)), at: view.moment), from: me)
      }
      drainMainQueue(seconds: 0.005)
    }
    XCTAssertTrue(host.game.isFinished)
  }

  func testTheAutopilotWaitsUntilEveryPhoneHasShownTheTable() throws {
    let host = try makeHost(["Ann", "Player 2", "Merlin"], computerSeats: [2])
    let (ben, transport) = makeGuest(host)
    try join(ben, seat: host.players[1].id, name: "Ben")
    let autopilot = SeatAutopilot(
      session: host.session, authority: host.authority, pace: .init(patience: .seconds(3600)) { _ in .zero }
    )
    host.session.onGameSnapshot = { _, _ in autopilot.tableDidChange() }
    host.session.onGuestsChanged = { _ in autopilot.tableDidChange() }
    host.session.onTableShown = { autopilot.tableDidChange() }
    let ann = host.players[0].id
    func round() -> Int { host.authority.table.deal?.roundIndex ?? -1 }
    try host.session.startGame(startingDealer: ann, rules: GameRules())
    drainMainQueue()
    XCTAssertEqual(host.authority.table.stage, .readyToDeal(dealer: ann))

    host.session.seatDidShowTable(ann, revision: host.session.revision)
    drainMainQueue()
    XCTAssertEqual(host.authority.table.stage, .readyToDeal(dealer: ann), "Ben is still watching")
    XCTAssertEqual(ben.revision, host.session.revision)
    ben.confirmTableShown()
    drainMainQueue()
    XCTAssertEqual(round(), 0, "both have seen everything")

    // Ben's phone is gone, nobody waits for it any more.
    let agent = HeuristicAgent()
    transport.emitsConnectedOnConnect = false
    transport.simulateConnectionLoss()
    drainMainQueue()
    host.session.setStandIn(for: host.players[1].id, true)
    var steps = 0
    while round() == 0, steps < 200 {
      steps += 1
      let view = host.authority.table.view(for: ann)
      if view.stage.waitingFor.contains(ann), view.options != .deal {
        host.session.submit(.action(try XCTUnwrap(agent.action(for: view)), at: view.moment), from: ann)
      }
      host.session.seatDidShowTable(ann, revision: host.session.revision)
      drainMainQueue(seconds: 0.01)
    }
    XCTAssertEqual(round(), 1)
  }
}
