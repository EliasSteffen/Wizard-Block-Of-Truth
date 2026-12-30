import Foundation
import WizardDomain
import XCTest
@testable import WizardCardPlay

/// Plays whole games with arbitrary allowed actions, to find combinations nobody thought of.
final class SimulationTests: XCTestCase {
  private static let ruleSets: [GameRules] = [
    GameRules(),
    GameRules(gameConstraints: [.betSumNotEqualHandSize], specialCards: SpecialCard.edition30),
    GameRules(gameConstraints: [.leadingDealerMayNotEvenBets], specialCards: [.vampire, .werewolf, .witch]),
    GameRules(bidding: .hidden, length: .tournament, specialCards: SpecialCard.edition25),
    GameRules(bidding: .secret, specialCards: SpecialCard.edition30, foresight: true),
    GameRules(length: .maximus, specialCards: SpecialCard.edition30),
  ]

  private func randomAction(for options: SeatOptions, using generator: inout SeededGenerator) -> SeatAction? {
    switch options {
    case .nothing: return nil
    case .deal: return .deal
    case .chooseTrump(let trumps): return trumps.randomElement(using: &generator).map { .chooseTrump($0) }
    case .bet(let bets): return bets.randomElement(using: &generator).map { .bet($0) }
    case .play(let cards): return cards.randomElement(using: &generator).map { .play($0) }
    case .declare(let declarations): return declarations.randomElement(using: &generator).map { .declare($0) }
    case .changeBet(let bets): return bets.randomElement(using: &generator).map { .changeBet($0) }
    case .pass(let cards): return cards.randomElement(using: &generator).map { .pass($0) }
    case .exchange(let gives, let takes):
      guard let give = gives.randomElement(using: &generator), let take = takes.randomElement(using: &generator) else {
        return nil
      }
      return .exchange(give: give, take: take)
    }
  }

  /// Every card is in exactly one place.
  private func assertNoCardIsLostOrDoubled(_ table: CardTable, seed: UInt64) {
    guard let deal = table.deal else { return }
    var cards = deal.hands.values.flatMap { $0 } + (deal.trick?.plays.map(\.card) ?? [])
    for completed in deal.completedTricks {
      var plays = completed.trick.plays.map(\.card)
      if let exchange = completed.exchange, let index = plays.firstIndex(of: exchange.took) {
        plays[index] = exchange.gave
      }
      cards += plays
    }
    if case .pass(let passed)? = deal.followUps.first { cards += passed.values }
    if let turnedUp = deal.turnedUp { cards.append(turnedUp) }
    XCTAssertEqual(Set(cards).count, cards.count, "A card exists twice (seed \(seed)).")
  }

  func testRandomGamesAlwaysReachTheEnd() throws {
    try playRandomGames(seeds: 0..<60)
  }

  func testMoreRandomGamesReachTheEnd() throws {
    try playRandomGames(seeds: 60..<120)
  }

  private func playRandomGames(seeds: Range<UInt64>) throws {
    for seed in seeds {
      let rules = Self.ruleSets[Int(seed) % Self.ruleSets.count]
      var generator = SeededGenerator(seed: seed)
      var test = try TestTable(players: 2 + Int(seed) % 5, rules: rules)
      var steps = 0
      while test.table.stage != .finished {
        steps += 1
        guard steps < 5_000 else { return XCTFail("Seed \(seed) never ends.") }
        let waiting = test.table.stage.waitingFor
        XCTAssertFalse(waiting.isEmpty)
        for id in test.ids where !waiting.contains(id) {
          XCTAssertEqual(test.table.options(for: id), .nothing)
        }
        let seat = try XCTUnwrap(waiting.randomElement(using: &generator))
        let options = test.table.view(for: seat).options
        let action = try XCTUnwrap(randomAction(for: options, using: &generator), "Seed \(seed): \(options)")
        try test.table.apply(action, by: seat, shuffler: SeededShuffler(seed: generator.next()))
        assertNoCardIsLostOrDoubled(test.table, seed: seed)

        // The app may be closed at any moment.
        if steps.isMultiple(of: 7) {
          XCTAssertEqual(try CardTable(game: test.table.game, deal: test.table.deal), test.table, "Seed \(seed)")
        }
      }
      XCTAssertTrue(test.table.game.isFinished)
      for round in test.table.game.rounds {
        let won = round.entries.values.reduce(0) { $0 + ($1.got ?? 0) }
        if round.bombPlayed {
          XCTAssertTrue((round.handSize - 2...round.handSize - 1).contains(won))
        } else {
          XCTAssertEqual(won, round.handSize)
        }
      }
    }
  }

  // MARK: - Secrecy

  /// Everything a player can't know is replaced; their view must stay the same.
  func testAViewDoesNotDependOnUnseenCards() throws {
    for seed in 0..<UInt64(60) {
      let rules = Self.ruleSets[Int(seed) % Self.ruleSets.count]
      var generator = SeededGenerator(seed: seed)
      var test = try TestTable(players: 3 + Int(seed) % 4, rules: rules)
      for _ in 0..<150 where test.table.stage != .finished {
        let seat = try XCTUnwrap(test.table.stage.waitingFor.randomElement(using: &generator))
        let action = try XCTUnwrap(randomAction(for: test.table.options(for: seat), using: &generator))
        try test.table.apply(action, by: seat, shuffler: SeededShuffler(seed: generator.next()))

        guard let deal = test.table.deal else { continue }
        let viewer = try XCTUnwrap(test.ids.randomElement(using: &generator))
        var other = deal
        let isForesight = test.table.game.isForesightRound(at: deal.roundIndex)
        // Swap what the viewer can't see for a card that can't be in the game.
        for id in test.ids where (id == viewer) == isForesight {
          other.hands[id] = deal.hands[id]?.map { _ in "r1" }
        }
        other.reserve = deal.reserve.map { _ in "r1" }
        if case .pass(let cards)? = deal.followUps.first {
          other.followUps[0] = .pass(cards.mapValues { _ in "r1" })
        }
        let swapped = CardTable(unchecked: test.table.game.withSecretBetsChanged(for: viewer), deal: other)
        XCTAssertEqual(test.table.view(for: viewer), swapped.view(for: viewer), "Seed \(seed) gives something away.")
      }
    }
  }

  // MARK: - Computer player

  func testTheComputerPlayerFinishesGamesAndPlaysSensibly() throws {
    let agent = HeuristicAgent()
    var made = 0
    var bets = 0
    for seed in 0..<UInt64(36) {
      let rules = Self.ruleSets[Int(seed) % Self.ruleSets.count]
      var generator = SeededGenerator(seed: seed)
      var test = try TestTable(players: 2 + Int(seed) % 5, rules: rules)
      while test.table.stage != .finished {
        let seat = try XCTUnwrap(test.table.stage.waitingFor.first)
        let view = test.table.view(for: seat)
        let action = try XCTUnwrap(agent.action(for: view), "No answer to \(view.options)")
        try test.table.apply(action, by: seat, shuffler: SeededShuffler(seed: generator.next()))
      }
      let entries = test.table.game.rounds.flatMap(\.entries.values)
      bets += entries.count
      made += entries.count { $0.bet == $0.got }
    }
    let rate = Double(made) / Double(bets)
    print("Computer player keeps \(Int(rate * 100)) % of its bets")
    XCTAssertGreaterThan(rate, 0.35)
  }

  func testTheComputerPlayerWaitsForItsTurn() throws {
    let test = try TestTable()
    XCTAssertNil(HeuristicAgent().action(for: test.view(1)))
    XCTAssertEqual(HeuristicAgent().action(for: test.view(0)), .deal)
  }
}

extension Game {
  fileprivate func withSecretBetsChanged(for viewer: UUID) -> Game {
    guard rounds.indices.contains(currentRoundIndex), !areBetsRevealed(inRoundAt: currentRoundIndex) else { return self }
    var copy = self
    for player in players where player.id != viewer {
      guard let bet = copy.rounds[currentRoundIndex].entries[player.id]?.bet else { continue }
      copy.rounds[currentRoundIndex].entries[player.id]?.bet = bet == 0 ? 1 : 0
    }
    return copy
  }
}
