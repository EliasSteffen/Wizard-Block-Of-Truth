import XCTest
@testable import WizardNet
@testable import WizardDomain

/// Rule variants and player profiles in a multi-phone session.
@MainActor
final class RuleVariantsNetTests: XCTestCase {
  private let players = NetTestSupport.players(["Hanna", "Bob", "Carol"])

  /// The caller keeps the host alive (the transport only references it weakly).
  private func makeHost(game: Game? = nil, transport: MockHostTransport) throws -> HostSessionService {
    let host = HostSessionService(
      initialGame: try game ?? NetTestSupport.setupGame(players),
      sessionCode: NetTestSupport.sessionCode,
      transport: transport,
      hostReservedPlayerId: players[0].id,
      timing: NetTestSupport.quietTiming
    )
    try host.start()
    return host
  }

  private func makeGuest(_ hostTransport: MockHostTransport) -> GuestSessionService {
    GuestSessionService(
      sessionCode: NetTestSupport.sessionCode,
      guestToken: nil,
      transport: MockGuestTransport(host: hostTransport),
      timing: NetTestSupport.quietTiming
    )
  }

  // MARK: - Rules

  func testGuestsReceiveTheRulesPickedAtTheStart() throws {
    let transport = MockHostTransport()
    let host = try makeHost(transport: transport)
    let guest = makeGuest(transport)
    try join(guest, seat: players[1].id, name: "Bob")

    let rules = GameRules(bidding: .secret, length: .tournament, specialCards: [.cloud, .witch], foresight: true)
    let received = expectation(description: "snapshot with rules")
    received.assertForOverFulfill = false
    var game: Game?
    guest.onGameSnapshot = { snapshot, _ in
      guard snapshot.hasStarted else { return }
      game = snapshot
      received.fulfill()
    }
    try host.startGame(startingDealer: players[0].id, rules: rules)
    wait(for: [received], timeout: 2)
    XCTAssertEqual(game?.rules, rules)
    XCTAssertEqual(game?.currentRound?.handSize, 2, "a tournament with three players starts with two cards")
  }

  func testLeadingDealerBetsLastWithTheCanadianRule() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try Game(id: UUID(), name: "Canada", mode: .multiPhone, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    // Bob makes a bet of one and leads; he deals round 2.
    for (player, value) in zip(players, [0, 1, 0]) {
      try game.apply(.submitBet(playerId: player.id, roundIndex: 0, bet: value))
      try game.apply(.submitGot(playerId: player.id, roundIndex: 0, got: value))
    }
    try game.apply(.finalizeCurrentRound())
    XCTAssertEqual(game.currentRound?.dealer, players[1].id)

    let transport = MockHostTransport()
    let host = try makeHost(game: game, transport: transport)
    let guest = makeGuest(transport)
    try join(guest, seat: players[1].id, name: "Bob")

    XCTAssertTrue(CommandAuthorizer.mustBetLast(players[1].id, in: host.game, roundIndex: 1))
    XCTAssertEqual(
      try submit(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 0), as: guest),
      .rejected(.betsIncomplete)
    )
    XCTAssertNil(host.applyHostCommands([
      .submitBet(playerId: players[0].id, roundIndex: 1, bet: 0),
      .submitBet(playerId: players[2].id, roundIndex: 1, bet: 1),
    ]))
    drainMainQueue()
    XCTAssertFalse(CommandAuthorizer.mustBetLast(players[1].id, in: host.game, roundIndex: 1))
    XCTAssertEqual(
      try submit(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 1), as: guest),
      .rejected(.betSumEqualsHandSize(handSize: 2))
    )
    XCTAssertEqual(try submit(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 2), as: guest), .accepted)
  }

  func testSecretBetsMayComeOutEven() throws {
    let transport = MockHostTransport()
    let host = try makeHost(transport: transport)
    let guest = makeGuest(transport)
    try join(guest, seat: players[1].id, name: "Bob")
    try host.startGame(
      startingDealer: players[0].id,
      rules: GameRules(gameConstraints: [.betSumNotEqualHandSize], bidding: .secret)
    )
    XCTAssertNil(host.applyHostCommands([
      .submitBet(playerId: players[0].id, roundIndex: 0, bet: 0),
      .submitBet(playerId: players[2].id, roundIndex: 0, bet: 0),
    ]))
    drainMainQueue()
    XCTAssertEqual(try submit(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 1), as: guest), .accepted)
  }

  // MARK: - Player profiles

  func testProfileIsAssignedToOneSeatOnlyAndFollowsTheName() throws {
    let transport = MockHostTransport()
    let host = try makeHost(transport: transport)
    let nora = UUID()

    try host.assignProfile(nora, name: "Nora", toSeat: players[1].id)
    XCTAssertEqual(host.game.players[1].name, "Nora")
    XCTAssertEqual(host.game.players[1].profileId, nora)

    // Same person, other seat: the first seat loses the link (and has to get another name first).
    try host.renameSeat(playerId: players[1].id, to: "Bob")
    XCTAssertNil(host.game.players[1].profileId, "another name may be another person")
    try host.assignProfile(nora, name: "Nora", toSeat: players[2].id)
    XCTAssertEqual(host.game.players.map(\.profileId), [nil, nil, nora])

    host.linkProfiles([players[0].id: nora])
    XCTAssertEqual(host.game.players.map(\.profileId), [nora, nil, nil])
    try host.renameSeat(playerId: players[0].id, to: "HANNA")
    XCTAssertEqual(host.game.players[0].profileId, nora, "same name in other letters")

    XCTAssertThrowsError(try host.assignProfile(UUID(), name: "Bob", toSeat: players[2].id)) { error in
      XCTAssertEqual(error as? HostSessionError, .nameTaken)
    }
  }

  func testGuestTakingALinkedSeatUnderAnotherNameDropsTheLink() throws {
    let transport = MockHostTransport()
    let host = try makeHost(transport: transport)
    let nora = UUID()
    let carol = UUID()
    host.linkProfiles([players[1].id: nora, players[2].id: carol])

    let guest = makeGuest(transport)
    try join(guest, seat: players[1].id, name: "Zoe")
    XCTAssertEqual(host.game.players[1].name, "Zoe")
    XCTAssertNil(host.game.players[1].profileId)

    let second = makeGuest(transport)
    try join(second, seat: players[2].id, name: "Carol")
    XCTAssertEqual(host.game.players[2].profileId, carol)
  }

  func testHostKeepsTheirProfileWhenChangingSeats() throws {
    let transport = MockHostTransport()
    let host = try makeHost(transport: transport)
    let hanna = UUID()
    host.linkProfiles([players[0].id: hanna])
    XCTAssertTrue(host.reserveHostSlot(playerId: players[2].id, displayName: "Hanna"))
    XCTAssertEqual(host.game.players.map(\.profileId), [nil, nil, hanna])
  }
}
