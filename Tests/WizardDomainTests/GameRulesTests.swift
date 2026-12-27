import XCTest
@testable import WizardDomain

/// Rule variants: game length, bidding style, Canadian rule, single special cards, presets.
final class GameRulesTests: XCTestCase {
  private func makeGame(players count: Int = 4, rules: GameRules) throws -> Game {
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: TestSupport.makePlayers(count), rules: rules)
    try game.apply(.startNewGame(startingDealer: game.players[0].id))
    return game
  }

  /// Plays the current round: `bets` and `got` in table order.
  private func playRound(_ game: inout Game, bets: [Int], got: [Int]) throws {
    let index = game.currentRoundIndex
    for (player, bet) in zip(game.players, bets) {
      try game.apply(.submitBet(playerId: player.id, roundIndex: index, bet: bet))
    }
    for (player, value) in zip(game.players, got) {
      try game.apply(.submitGot(playerId: player.id, roundIndex: index, got: value))
    }
    try game.apply(.finalizeCurrentRound())
  }

  // MARK: - Length

  func testClassicHandSizes() {
    XCTAssertEqual(GameLength.classic.handSizes(playerCount: 3), Array(1...20))
    XCTAssertEqual(GameLength.classic.handSizes(playerCount: 4), Array(1...15))
    XCTAssertEqual(GameLength.classic.handSizes(playerCount: 5), Array(1...12))
    XCTAssertEqual(GameLength.classic.handSizes(playerCount: 6), Array(1...10))
  }

  func testTournamentHasTenRoundsForEveryTableSize() {
    XCTAssertEqual(GameLength.tournament.handSizes(playerCount: 3), [2, 4, 6, 8, 10, 12, 14, 16, 18, 20])
    XCTAssertEqual(GameLength.tournament.handSizes(playerCount: 4), [1, 3, 5, 7, 9, 11, 12, 13, 14, 15])
    XCTAssertEqual(GameLength.tournament.handSizes(playerCount: 5), [2, 4, 5, 6, 7, 8, 9, 10, 11, 12])
    XCTAssertEqual(GameLength.tournament.handSizes(playerCount: 6), Array(1...10))
    XCTAssertEqual(GameLength.tournament.handSizes(playerCount: 2).count, 10)
  }

  func testMaximusDealsTheWholeDeckFiveTimes() {
    XCTAssertEqual(GameLength.maximus.handSizes(playerCount: 3), [20, 20, 20, 20, 20])
    XCTAssertEqual(GameLength.maximus.handSizes(playerCount: 6), [10, 10, 10, 10, 10])
  }

  func testShortGameIsClampedToTheClassicLength() {
    XCTAssertEqual(GameLength.short(rounds: 5).handSizes(playerCount: 4), [1, 2, 3, 4, 5])
    XCTAssertEqual(GameLength.short(rounds: 99).handSizes(playerCount: 6), Array(1...10))
    XCTAssertEqual(GameLength.short(rounds: 0).handSizes(playerCount: 6), [1])
  }

  func testTournamentGameFollowsItsHandSizesAndEndsAfterTenRounds() throws {
    var game = try makeGame(rules: GameRules(length: .tournament))
    XCTAssertEqual(game.totalRoundsPlanned, 10)
    var played: [Int] = []
    while !game.isFinished {
      let handSize = try XCTUnwrap(game.currentRound?.handSize)
      played.append(handSize)
      XCTAssertEqual(game.isLastRound(at: game.currentRoundIndex), played.count == 10)
      try playRound(&game, bets: [0, 0, 0, 0], got: [handSize, 0, 0, 0])
    }
    XCTAssertEqual(played, [1, 3, 5, 7, 9, 11, 12, 13, 14, 15])
    XCTAssertEqual(game.rounds.count, 10)
    XCTAssertThrowsError(try game.apply(.finalizeCurrentRound())) { error in
      XCTAssertEqual(error as? DomainError, .roundAlreadyFinalized)
    }
  }

  func testMaximusGameEndsAfterFiveRoundsAlthoughEveryHandIsTheLargest() throws {
    var game = try makeGame(players: 6, rules: GameRulesPreset.maximus.rules)
    for round in 1...5 {
      XCTAssertFalse(game.isFinished, "round \(round)")
      XCTAssertEqual(game.currentRound?.handSize, 10)
      try playRound(&game, bets: [0, 0, 0, 0, 0, 0], got: [10, 0, 0, 0, 0, 0])
    }
    XCTAssertTrue(game.isFinished)
    XCTAssertEqual(game.rounds.count, 5)
  }

  func testLengthIsLockedOnceTheGameStarted() throws {
    var game = try makeGame(rules: GameRules())
    var longer = game.rules
    longer.length = .tournament
    XCTAssertThrowsError(try game.setRules(longer)) { error in
      XCTAssertEqual(error as? DomainError, .constraintsLocked)
    }
    var secret = game.rules
    secret.bidding = .secret
    try game.setRules(secret)
    XCTAssertEqual(game.rules.bidding, .secret)
  }

  // MARK: - Bet-sum rules

  func testNeverEvenExemptionOnlyCoversAOneCardRound() throws {
    let rules = GameRulesPreset.tournament.rules
    let four = try makeGame(players: 4, rules: rules)
    XCTAssertEqual(four.gameConstraints(forRoundAt: 0), [], "one card")
    XCTAssertEqual(four.gameConstraints(forRoundAt: 1), [.betSumNotEqualHandSize])
    let three = try makeGame(players: 3, rules: rules)
    XCTAssertEqual(three.gameConstraints(forRoundAt: 0), [.betSumNotEqualHandSize], "starts with two cards")
  }

  func testCanadianRuleOnlyRestrictsADealerWhoLeadsAlone() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try makeGame(rules: rules)
    let players = game.players

    // Round 1: everyone has 0 points, nobody leads.
    XCTAssertNil(game.soleLeader(beforeRoundAt: 0))
    XCTAssertEqual(game.gameConstraints(forRoundAt: 0), [])

    // Player 2 (the next dealer) makes a bet of 1 (30 points), the others hit 0 (20 points).
    try playRound(&game, bets: [0, 1, 0, 0], got: [0, 1, 0, 0])
    XCTAssertEqual(game.currentRound?.dealer, players[1].id)
    XCTAssertEqual(game.soleLeader(beforeRoundAt: 1), players[1].id)
    XCTAssertEqual(game.gameConstraints(forRoundAt: 1), [.leadingDealerMayNotEvenBets])

    for player in [players[2], players[3], players[0]] {
      XCTAssertNil(game.forbiddenBet(for: players[1].id, inRoundAt: 1), "not all other bets are in")
      try game.apply(.submitBet(playerId: player.id, roundIndex: 1, bet: 0))
    }
    XCTAssertEqual(game.forbiddenBet(for: players[1].id, inRoundAt: 1), 2)
    XCTAssertNil(game.forbiddenBet(for: players[0].id, inRoundAt: 1), "only the dealer is restricted")

    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 2))
    XCTAssertFalse(Constraint.GameConstraint.leadingDealerMayNotEvenBets.isSatisfied(round: game.rounds[1], players: players))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 1))
    XCTAssertTrue(Constraint.GameConstraint.leadingDealerMayNotEvenBets.isSatisfied(round: game.rounds[1], players: players))
  }

  func testCanadianRuleAllowsZeroAndIgnoresTies() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try makeGame(rules: rules)
    let players = game.players
    try playRound(&game, bets: [0, 1, 0, 0], got: [0, 1, 0, 0])

    // Others bet 2 of 2: a zero would make it even and stays allowed.
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 1, bet: 2))
    try game.apply(.submitBet(playerId: players[3].id, roundIndex: 1, bet: 0))
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 1, bet: 0))
    XCTAssertNil(game.forbiddenBet(for: players[1].id, inRoundAt: 1))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 0))
    XCTAssertTrue(Constraint.GameConstraint.leadingDealerMayNotEvenBets.isSatisfied(round: game.rounds[1], players: players))

    // Shared lead: the dealer is free.
    var tied = try makeGame(rules: rules)
    try playRound(&tied, bets: [0, 0, 1, 0], got: [1, 0, 0, 0])
    XCTAssertEqual(tied.currentRound?.dealer, tied.players[1].id)
    XCTAssertNil(tied.soleLeader(beforeRoundAt: 1), "players 2 and 4 share the lead")
    XCTAssertEqual(tied.gameConstraints(forRoundAt: 1), [])
  }

  func testCanadianRuleDoesNotBlockCorrections() throws {
    var rules = GameRules()
    rules.betSumRule = .leadingDealer
    var game = try makeGame(rules: rules)
    let players = game.players
    try playRound(&game, bets: [0, 1, 0, 0], got: [0, 1, 0, 0])
    try playRound(&game, bets: [0, 1, 0, 0], got: [0, 1, 1, 0])
    let entries = [
      players[0].id: RoundEntry(bet: 0, got: 0),
      players[1].id: RoundEntry(bet: 2, got: 2),
      players[2].id: RoundEntry(bet: 0, got: 0),
      players[3].id: RoundEntry(bet: 0, got: 0),
    ]
    try game.apply(.editFinalizedRound(roundIndex: 1, entries: entries, bombPlayed: false, cloudCardPlayed: false))
    XCTAssertEqual(game.rounds[1].entries[players[1].id]?.bet, 2)
  }

  func testForbiddenBetWithNeverEvenRule() throws {
    var game = try makeGame(players: 3, rules: GameRules(gameConstraints: [.betSumNotEqualHandSize]))
    let players = game.players
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 1))
    XCTAssertNil(game.forbiddenBet(for: players[2].id, inRoundAt: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    XCTAssertEqual(game.forbiddenBet(for: players[2].id, inRoundAt: 0), 0)
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 1))
    XCTAssertNil(game.forbiddenBet(for: players[2].id, inRoundAt: 0), "already overbid")
  }

  func testBetSumRuleReadsAndWritesConstraints() {
    var rules = GameRules(gameConstraints: [.betSumNotEqualHandSize])
    XCTAssertEqual(rules.betSumRule, .neverEven)
    rules.betSumRule = .leadingDealer
    XCTAssertEqual(rules.gameConstraints, [.leadingDealerMayNotEvenBets])
    rules.betSumRule = .any
    XCTAssertEqual(rules.gameConstraints, [])
  }

  // MARK: - Bidding style

  func testSecretBetsHaveNoSumRuleAndAreRevealedInTime() throws {
    for style in [BiddingStyle.hidden, .secret] {
      var game = try makeGame(players: 3, rules: GameRules(gameConstraints: [.betSumNotEqualHandSize], bidding: style))
      XCTAssertEqual(game.gameConstraints(forRoundAt: 0), [])
      XCTAssertFalse(game.rules.betSumRuleApplies)
      XCTAssertFalse(game.areBetsRevealed(inRoundAt: 0))
      for player in game.players {
        try game.apply(.submitBet(playerId: player.id, roundIndex: 0, bet: 0))
      }
      XCTAssertEqual(game.areBetsRevealed(inRoundAt: 0), style == .hidden)
      for (index, player) in game.players.enumerated() {
        try game.apply(.submitGot(playerId: player.id, roundIndex: 0, got: index == 0 ? 1 : 0))
      }
      XCTAssertTrue(game.areBetsRevealed(inRoundAt: 0))
    }
    XCTAssertTrue(try makeGame(rules: GameRules()).areBetsRevealed(inRoundAt: 0))
  }

  func testForesightOnlyInOneCardRounds() throws {
    let classic = try makeGame(rules: GameRules(foresight: true))
    XCTAssertTrue(classic.isForesightRound(at: 0))
    XCTAssertFalse(classic.isForesightRound(at: 1))
    XCTAssertFalse(try makeGame(rules: GameRules(length: .maximus, foresight: true)).isForesightRound(at: 0))
    XCTAssertFalse(try makeGame(rules: GameRules()).isForesightRound(at: 0))
  }

  // MARK: - Special cards

  func testBombAndCloudNeedTheirOwnCard() throws {
    var game = try makeGame(rules: GameRules(specialCards: [.cloud, .dragon]))
    XCTAssertTrue(game.playWithSpecialCards)
    XCTAssertThrowsError(try game.apply(.setBombPlayed(roundIndex: 0, played: true))) { error in
      XCTAssertEqual(error as? DomainError, .specialCardsNotEnabled)
    }
    try playRound(&game, bets: [0, 0, 0, 0], got: [1, 0, 0, 0])
    let entries = game.rounds[0].entries
    XCTAssertThrowsError(
      try game.apply(.editFinalizedRound(roundIndex: 0, entries: entries, bombPlayed: true, cloudCardPlayed: false))
    )
    try game.apply(.editFinalizedRound(roundIndex: 0, entries: entries, bombPlayed: false, cloudCardPlayed: true))
    XCTAssertTrue(game.rounds[0].cloudCardResolved)
  }

  // MARK: - Codable

  func testRulesSurviveARoundTrip() throws {
    let rules = GameRules(
      gameConstraints: [.leadingDealerMayNotEvenBets],
      bidding: .secret,
      length: .short(rounds: 7),
      specialCards: [.witch, .bomb],
      foresight: true
    )
    let game = try makeGame(rules: rules)
    let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
    XCTAssertEqual(decoded, game)
    XCTAssertEqual(try JSONDecoder().decode(GameRules.self, from: JSONEncoder().encode(rules)), rules)
    for length in [GameLength.classic, .tournament, .maximus, .short(rounds: 4)] {
      XCTAssertEqual(try JSONDecoder().decode(GameLength.self, from: JSONEncoder().encode(length)), length)
    }
  }

  func testGameSavedByAnOlderVersionKeepsItsRules() throws {
    let json = """
    {
      "id": "00000000-0000-0000-0000-0000000000AA",
      "name": "Old", "mode": "singlePhone", "playWithSpecialCards": true,
      "players": [
        {"id": "00000000-0000-0000-0000-000000000001", "name": "A"},
        {"id": "00000000-0000-0000-0000-000000000002", "name": "B"},
        {"id": "00000000-0000-0000-0000-000000000003", "name": "C"},
        {"id": "00000000-0000-0000-0000-000000000004", "name": "D"}
      ],
      "rounds": [], "currentRoundIndex": 0, "gameConstraints": ["betSumNotEqualHandSize"]
    }
    """
    let game = try JSONDecoder().decode(Game.self, from: Data(json.utf8))
    XCTAssertEqual(game.rules, GameRules(gameConstraints: [.betSumNotEqualHandSize], specialCards: SpecialCard.edition25))
    XCTAssertEqual(game.totalRoundsPlanned, 15)
    XCTAssertTrue(game.players.allSatisfy { $0.profileId == nil })
    let plain = try JSONDecoder().decode(
      Game.self,
      from: Data(json.replacingOccurrences(of: "\"playWithSpecialCards\": true", with: "\"playWithSpecialCards\": false").utf8)
    )
    XCTAssertFalse(plain.playWithSpecialCards)
    XCTAssertEqual(try JSONDecoder().decode(GameRules.self, from: Data("{}".utf8)), GameRules())
  }

  // MARK: - Presets

  func testPresetsAreRecognizedFromTheirRules() {
    for preset in GameRulesPreset.allCases {
      XCTAssertEqual(GameRulesPreset(matching: preset.rules), preset)
    }
    var custom = GameRulesPreset.classic.rules
    custom.foresight = true
    XCTAssertNil(GameRulesPreset(matching: custom))
  }
}
