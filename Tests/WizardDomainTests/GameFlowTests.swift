import XCTest
@testable import WizardDomain

final class GameFlowTests: XCTestCase {
  func testStartNewGameCreatesRound1() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(
      id: UUID(),
      name: "Test",
      mode: .singlePhone,
      players: players
    )

    XCTAssertFalse(game.hasStarted)
    XCTAssertTrue(game.rounds.isEmpty)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    XCTAssertTrue(game.hasStarted)

    XCTAssertEqual(game.rounds.count, 1)
    XCTAssertEqual(game.currentRoundIndex, 0)
    XCTAssertEqual(game.currentRound?.handSize, 1)
    XCTAssertEqual(game.currentRound?.dealer, players[0].id)
    XCTAssertFalse(game.currentRound?.isFinalized ?? true)
  }

  func testStartNewGameRejectsUnknownDealer() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    let unknown = UUID()
    XCTAssertThrowsError(try game.apply(.startNewGame(startingDealer: unknown))) { err in
      XCTAssertEqual(err as? DomainError, .unknownPlayerId(unknown))
    }
  }

  func testStartNewGameRejectsWhenAlreadyStarted() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    XCTAssertThrowsError(try game.apply(.startNewGame(startingDealer: players[1].id))) { err in
      XCTAssertEqual(err as? DomainError, .gameAlreadyStarted)
    }
  }

  func testMarkCloudCardResolvedSetsFlag() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    XCTAssertFalse(game.rounds[0].cloudCardResolved)
    try game.apply(.markCloudCardResolved(roundIndex: 0))
    XCTAssertTrue(game.rounds[0].cloudCardResolved)
  }

  func testRestartRoundForgetsBetsAndTrump() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players)
    try game.apply(.startNewGame(startingDealer: players[1].id))
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 1))
    try game.apply(.setTrump(roundIndex: 0, trump: .red))
    try game.apply(.restartRound(roundIndex: 0))
    XCTAssertEqual(game.rounds, [
      Round(
        handSize: 1,
        dealer: players[1].id,
        entries: Dictionary(uniqueKeysWithValues: players.map { ($0.id, RoundEntry()) })
      )
    ])
    XCTAssertThrowsError(try game.apply(.restartRound(roundIndex: 1))) { error in
      XCTAssertEqual(error as? DomainError, .invalidRoundIndex(1))
    }
  }

  func testAFinalizedRoundCannotRestart() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    for (index, player) in players.enumerated() {
      try game.apply(.submitBet(playerId: player.id, roundIndex: 0, bet: 0))
      try game.apply(.submitGot(playerId: player.id, roundIndex: 0, got: index == 0 ? 1 : 0))
    }
    try game.apply(.finalizeCurrentRound())
    XCTAssertThrowsError(try game.apply(.restartRound(roundIndex: 0))) { error in
      XCTAssertEqual(error as? DomainError, .roundAlreadyFinalized)
    }
  }

  func testComputerPlayersAreStoredAndMissingInOlderGames() throws {
    let person = Player(id: UUID(), name: "Nora")
    let computer = Player(id: UUID(), name: "Merlin", isComputer: true)
    let game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: [person, computer])
    let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
    XCTAssertEqual(decoded, game)
    XCTAssertEqual(decoded.mode, .cardPlay)

    let personJSON = String(decoding: try JSONEncoder().encode(person), as: UTF8.self)
    XCTAssertFalse(personJSON.contains("isComputer"), "older apps read people as before")
    let legacy = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Nora"}"#
    XCTAssertFalse(try JSONDecoder().decode(Player.self, from: Data(legacy.utf8)).isComputer)
  }

  func testRoundDecodesLegacyJSONWithoutCloudCardResolved() throws {
    let players = TestSupport.makePlayers(1)
    let pid = players[0].id
    let round = Round(handSize: 1, dealer: pid, entries: [pid: RoundEntry()], isFinalized: false, cloudCardResolved: true)
    let data = try JSONEncoder().encode(round)
    var jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    jsonObject.removeValue(forKey: "cloudCardResolved")
    let legacyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [])
    let decoded = try JSONDecoder().decode(Round.self, from: legacyData)
    XCTAssertFalse(decoded.cloudCardResolved)
  }

  func testFinalizeCurrentRoundRequiresAllInputs() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Ensure we don't trip the classic bet-sum constraint for handSize=1.
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))

    XCTAssertThrowsError(try game.apply(.finalizeCurrentRound())) { err in
      XCTAssertEqual(err as? DomainError, .missingInputs)
    }
  }

  func testFinalizeCurrentRoundAllowsBetSumEqualHandSizeWhenGotSumValid() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Bet sum equals handSize (1), e.g. after cloud adjustment — finalize must not reject on bet-sum rule.
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 1))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))

    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))

    XCTAssertNoThrow(try game.apply(.finalizeCurrentRound()))
    XCTAssertTrue(game.rounds[0].isFinalized)
  }

  func testFinalizeAfterSimulatedCloudBetAdjustmentSucceeds() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Legal bidding: sum 0 ≠ handSize 1.
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))
    // Cloud: one player +1 → sum equals hand size.
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 1))

    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))

    XCTAssertNoThrow(try game.apply(.finalizeCurrentRound()))
    XCTAssertTrue(game.rounds[0].isFinalized)
  }

  func testFinalizeCurrentRoundAdvancesDealerAndAppendsNextRound() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Round 1, handSize=1
    // Ensure betSum != 1.
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))

    // gotSum must equal 1.
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))

    try game.apply(.finalizeCurrentRound())

    XCTAssertTrue(game.rounds[0].isFinalized)
    XCTAssertEqual(game.rounds.count, 2)
    XCTAssertEqual(game.currentRoundIndex, 1)
    XCTAssertEqual(game.rounds[1].handSize, 2)
    XCTAssertEqual(game.rounds[1].dealer, players[1].id) // P1 -> P2
  }

  func testScoreboardDisplayValuesResetAfterFinalize() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))
    try game.apply(.finalizeCurrentRound())

    XCTAssertNil(game.scoreboardDisplayValues(for: players[0].id).bet)
    XCTAssertNil(game.scoreboardDisplayValues(for: players[0].id).got)

    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 1, bet: 1))
    XCTAssertEqual(game.scoreboardDisplayValues(for: players[0].id).bet, 1)
    XCTAssertNil(game.scoreboardDisplayValues(for: players[0].id).got)
    XCTAssertNil(game.scoreboardDisplayValues(for: players[1].id).bet)

    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 1, bet: 1))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 1, bet: 0))
    XCTAssertEqual(game.scoreboardDisplayValues(for: players[0].id).bet, 1)
    XCTAssertNil(game.scoreboardDisplayValues(for: players[0].id).got)
  }

  func testScoreboardDisplayValuesNilBeforeFirstFinalize() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    XCTAssertEqual(game.scoreboardDisplayValues(for: players[0].id).bet, nil)

    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    XCTAssertEqual(game.scoreboardDisplayValues(for: players[0].id).bet, 0)
    XCTAssertEqual(game.scoreboardDisplayValues(for: players[1].id).bet, nil)
  }

  func testTotalsSumFromFinalizedRoundsOnly() throws {
    let players = TestSupport.makePlayers(2)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Round 1, handSize=1, avoid betSum==1 by using (0,0)
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))

    let beforeFinalize = try game.totalPoints()
    XCTAssertEqual(beforeFinalize[players[0].id], 0)
    XCTAssertEqual(beforeFinalize[players[1].id], 0)

    try game.apply(.finalizeCurrentRound())

    let totals = try game.totalPoints()
    // P1 bet0 got1 => -10, P2 bet0 got0 => +20
    XCTAssertEqual(totals[players[0].id], -10)
    XCTAssertEqual(totals[players[1].id], 20)
  }

  func testConstraintsCanOnlyChangeBeforeFirstFinalize() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Allowed before finalize.
    XCTAssertNoThrow(try game.setGameConstraints([]))

    // Finalize round 1 (need valid inputs).
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))
    try game.apply(.finalizeCurrentRound())

    // Now locked.
    XCTAssertThrowsError(try game.setGameConstraints([.betSumNotEqualHandSize])) { err in
      XCTAssertEqual(err as? DomainError, .constraintsLocked)
    }
  }

  func testSubmitBetRejectsOutOfRangeImmediately() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    XCTAssertThrowsError(try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 2))) { err in
      XCTAssertEqual(err as? DomainError, .invalidBet(playerId: players[0].id, bet: 2, handSize: 1))
    }
  }

  func testFinalizeCurrentRoundRejectsWrongGotSum() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // Valid bets (avoid betSum==1).
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))

    // gotSum should be 1, but we make it 0.
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))

    XCTAssertThrowsError(try game.apply(.finalizeCurrentRound())) { err in
      XCTAssertEqual(err as? DomainError, .constraintNotSatisfied(.round(.gotSumEqualsHandSize)))
    }
  }

  func testSubmitGotRejectsOutOfRangeImmediately() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    XCTAssertThrowsError(try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 2))) { err in
      XCTAssertEqual(err as? DomainError, .invalidGot(playerId: players[0].id, got: 2, handSize: 1))
    }
  }

  func testSubmitBetRejectsUnknownPlayer() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    let unknown = UUID()
    XCTAssertThrowsError(try game.apply(.submitBet(playerId: unknown, roundIndex: 0, bet: 0))) { err in
      XCTAssertEqual(err as? DomainError, .unknownPlayerId(unknown))
    }
  }

  func testSubmitGotRejectsInvalidRoundIndex() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    XCTAssertThrowsError(try game.apply(.submitGot(playerId: players[0].id, roundIndex: 99, got: 0))) { err in
      XCTAssertEqual(err as? DomainError, .invalidRoundIndex(99))
    }
  }

  func testFinalizeRejectsAlreadyFinalized() throws {
    let players = TestSupport.makePlayers(2)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // avoid betSum==1 by using (0,0)
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 1))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.finalizeCurrentRound())

    // Finalize advances to the next round; switch back to the finalized round.
    game.currentRoundIndex = 0
    XCTAssertThrowsError(try game.apply(.finalizeCurrentRound())) { err in
      XCTAssertEqual(err as? DomainError, .roundAlreadyFinalized)
    }
  }

  func testFinalizeWithBombConstraintVariant() throws {
    let players = TestSupport.makePlayers(3)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    // bets avoid betSum==1 by using (0,0,0)
    try game.apply(.submitBet(playerId: players[0].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[1].id, roundIndex: 0, bet: 0))
    try game.apply(.submitBet(playerId: players[2].id, roundIndex: 0, bet: 0))

    // For handSize=1, bomb constraint expects gotSum == 0.
    try game.apply(.submitGot(playerId: players[0].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[1].id, roundIndex: 0, got: 0))
    try game.apply(.submitGot(playerId: players[2].id, roundIndex: 0, got: 0))

    XCTAssertNoThrow(try game.apply(.finalizeCurrentRound(roundConstraints: [.gotSumEqualsHandSizeMinusOne])))
  }

  func testGameDefaultsToPlayWithSpecialCardsEnabled() throws {
    let players = TestSupport.makePlayers(3)
    let game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    XCTAssertTrue(game.playWithSpecialCards)
  }

  func testGameRoundTripsPlayWithSpecialCardsThroughCodable() throws {
    let players = TestSupport.makePlayers(3)
    let original = try Game(
      id: UUID(),
      name: "Test",
      mode: .singlePhone,
      playWithSpecialCards: false,
      players: players
    )
    let data = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(Game.self, from: data)
    XCTAssertFalse(decoded.playWithSpecialCards)
  }

  func testGameDecodesLegacyPayloadWithoutSpecialCardsFlagAsEnabled() throws {
    let players = TestSupport.makePlayers(3)
    let original = try Game(
      id: UUID(),
      name: "Legacy",
      mode: .singlePhone,
      playWithSpecialCards: false,
      players: players
    )

    let encoded = try JSONEncoder().encode(original)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    json.removeValue(forKey: "playWithSpecialCards")
    // Such old files don't know single special cards either.
    json.removeValue(forKey: "specialCards")

    let legacyData = try JSONSerialization.data(withJSONObject: json, options: [])
    let decoded = try JSONDecoder().decode(Game.self, from: legacyData)

    XCTAssertTrue(decoded.playWithSpecialCards)
    XCTAssertEqual(decoded.specialCards, SpecialCard.edition25)
  }

  func testTotalRoundsPlannedMatchesPlayerCountTable() throws {
    XCTAssertEqual(try Game(id: UUID(), name: "P2", mode: .singlePhone, players: TestSupport.makePlayers(2)).totalRoundsPlanned, 20)
    XCTAssertEqual(try Game(id: UUID(), name: "P3", mode: .singlePhone, players: TestSupport.makePlayers(3)).totalRoundsPlanned, 20)
    XCTAssertEqual(try Game(id: UUID(), name: "P4", mode: .singlePhone, players: TestSupport.makePlayers(4)).totalRoundsPlanned, 15)
    XCTAssertEqual(try Game(id: UUID(), name: "P5", mode: .singlePhone, players: TestSupport.makePlayers(5)).totalRoundsPlanned, 12)
    XCTAssertEqual(try Game(id: UUID(), name: "P6", mode: .singlePhone, players: TestSupport.makePlayers(6)).totalRoundsPlanned, 10)
  }

  func testFinalizeStopsAfterPlannedNumberOfRounds() throws {
    let players = TestSupport.makePlayers(6)
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[0].id))

    for roundIndex in 0..<game.totalRoundsPlanned {
      let handSize = game.rounds[roundIndex].handSize

      for player in players {
        try game.apply(.submitBet(playerId: player.id, roundIndex: roundIndex, bet: 0))
      }
      try game.apply(.submitGot(playerId: players[0].id, roundIndex: roundIndex, got: handSize))
      for player in players.dropFirst() {
        try game.apply(.submitGot(playerId: player.id, roundIndex: roundIndex, got: 0))
      }

      try game.apply(.finalizeCurrentRound())
    }

    XCTAssertEqual(game.rounds.count, game.totalRoundsPlanned)
    XCTAssertEqual(game.currentRoundIndex, game.totalRoundsPlanned - 1)
    XCTAssertTrue(game.rounds.last?.isFinalized == true)
  }
}

