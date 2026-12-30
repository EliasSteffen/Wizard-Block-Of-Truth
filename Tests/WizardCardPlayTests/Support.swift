import Foundation
import WizardDomain
import XCTest
@testable import WizardCardPlay

/// SplitMix64: the same seed always gives the same game.
struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

struct SeededShuffler: DeckShuffling {
  var seed: UInt64

  func shuffled(_ deck: [PlayingCard]) -> [PlayingCard] {
    var generator = SeededGenerator(seed: seed)
    return deck.shuffled(using: &generator)
  }
}

/// Deals known hands: one list per seat beginning left of the dealer, then the cards that stay on the deck.
struct StackedDeck: DeckShuffling {
  var hands: [[PlayingCard]]
  var rest: [PlayingCard] = []

  func shuffled(_ deck: [PlayingCard]) -> [PlayingCard] {
    let handSize = hands.first?.count ?? 0
    let dealt = (0..<handSize).flatMap { index in hands.map { $0[index] } }
    let used = Set(dealt + rest)
    return dealt + rest + deck.filter { !used.contains($0) }
  }
}

extension PlayingCard: ExpressibleByStringLiteral {
  /// "r7", "Wb", "dragon" (see `PlayingCard.code`).
  public init(stringLiteral value: String) {
    self = PlayingCard(code: value)!
  }
}

/// A table for tests: seats are numbers, 0 is the first player and the dealer of round 1.
struct TestTable {
  var table: CardTable
  let ids: [UUID]

  init(players: Int = 3, rules: GameRules = GameRules()) throws {
    let players = (0..<players).map { Player(id: UUID(), name: "P\($0)") }
    ids = players.map(\.id)
    var game = try Game(id: UUID(), name: "Test", mode: .cardPlay, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: ids[0]))
    table = try CardTable(game: game)
  }

  /// Plays ahead to a round with `handSize` cards without caring what happens. The dealer is 0 again afterwards.
  static func atRound(
    handSize: Int, players: Int = 3, specialCards: Set<SpecialCard> = [], bidding: BiddingStyle = .open
  ) throws -> TestTable {
    var test = try TestTable(players: players, rules: GameRules(bidding: bidding, specialCards: specialCards))
    var game = test.table.game
    game.rounds = [
      Round(handSize: handSize, dealer: test.ids[0], entries: game.rounds[0].entries)
    ]
    test.table = try CardTable(game: game)
    return test
  }

  mutating func deal(_ hands: [[PlayingCard]], rest: [PlayingCard] = []) throws {
    let dealer = try XCTUnwrap(ids.firstIndex(of: table.game.currentRound!.dealer))
    // `hands` are per seat number, dealing starts left of the dealer.
    let order = (1...ids.count).map { (dealer + $0) % ids.count }
    try table.apply(.deal, by: ids[dealer], shuffler: StackedDeck(hands: order.map { hands[$0] }, rest: rest))
  }

  mutating func act(_ seat: Int, _ action: SeatAction) throws {
    try table.apply(action, by: ids[seat], shuffler: SystemShuffler())
  }

  /// All bets, in the order the table asks for them.
  mutating func bet(_ bets: [Int]) throws {
    while case .bidding(let waiting) = table.stage, let next = waiting.first {
      let seat = ids.firstIndex(of: next)!
      try act(seat, .bet(bets[seat]))
    }
  }

  func view(_ seat: Int) -> SeatView { table.view(for: ids[seat]) }
  func hand(_ seat: Int) -> [PlayingCard] { table.deal?.hands[ids[seat]] ?? [] }
  func seat(_ id: UUID?) -> Int? { id.flatMap { ids.firstIndex(of: $0) } }
  var lastTrick: CompletedTrick? { table.deal?.completedTricks.last }
}

func assertThrows(
  _ expected: CardPlayError, file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> Void
) {
  XCTAssertThrowsError(try body(), file: file, line: line) { error in
    XCTAssertEqual(error as? CardPlayError, expected, file: file, line: line)
  }
}
