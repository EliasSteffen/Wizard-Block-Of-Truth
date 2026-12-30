import Foundation
import XCTest
@testable import WizardApp
@testable import WizardDomain

final class ProfileLinkingTests: XCTestCase {
  private let nora = ProfileIdentity(id: UUID(), name: "Nora")
  private let max = ProfileIdentity(id: UUID(), name: "Max")

  private func game(_ players: [Player]) throws -> Game {
    try Game(id: UUID(), name: "Friday", mode: .singlePhone, players: players)
  }

  func testPastGamesAreLinkedByName() throws {
    let stored = try game([Player(id: UUID(), name: " nora "), Player(id: UUID(), name: "Max")])
    let linked = try XCTUnwrap(ProfileLinking.linking(nora, in: stored, knownProfileIds: [nora.id]))
    XCTAssertEqual(linked.players.map(\.profileId), [nora.id, nil])
    XCTAssertNil(ProfileLinking.linking(nora, in: linked, knownProfileIds: [nora.id]), "already linked")
    XCTAssertNil(ProfileLinking.linking(ProfileIdentity(id: UUID(), name: "Ida"), in: stored, knownProfileIds: []))
  }

  func testASeatOfAnotherKnownProfileIsNeverTaken() throws {
    let other = UUID()
    let stored = try game([Player(id: UUID(), name: "Nora", profileId: other), Player(id: UUID(), name: "Max")])
    XCTAssertNil(ProfileLinking.linking(nora, in: stored, knownProfileIds: [nora.id, other]))
    XCTAssertNotNil(ProfileLinking.linking(nora, in: stored, knownProfileIds: [nora.id]), "that profile is gone")
  }

  func testAutomaticLinksUseEachProfileOnce() {
    let players = [
      Player(id: UUID(), name: "Nora", profileId: nora.id),
      Player(id: UUID(), name: "NORA"),
      Player(id: UUID(), name: "max"),
      Player(id: UUID(), name: "Tom"),
    ]
    XCTAssertEqual(ProfileLinking.automaticLinks(for: players, profiles: [nora, max]), [players[2].id: max.id])
  }

  func testTheComputerIsNobodyKnown() throws {
    let players = [Player(id: UUID(), name: "Nora", isComputer: true), Player(id: UUID(), name: "Max")]
    XCTAssertEqual(ProfileLinking.automaticLinks(for: players, profiles: [nora, max]), [players[1].id: max.id])
    XCTAssertNil(ProfileLinking.linking(nora, in: try game(players), knownProfileIds: [nora.id]))
  }

  func testGamesFromAnotherPhoneGetThisPhonesProfiles() throws {
    let foreign = try game([
      Player(id: UUID(), name: "Nora", profileId: UUID()),
      Player(id: UUID(), name: "Lea", profileId: UUID()),
      Player(id: UUID(), name: "Max"),
    ])
    XCTAssertEqual(
      ProfileLinking.relinked(foreign, profiles: [nora, max]).players.map(\.profileId),
      [nora.id, nil, max.id]
    )
  }

  func testRenamingAProfileRenamesItsSeats() throws {
    let stored = try game([Player(id: UUID(), name: "Noar", profileId: nora.id), Player(id: UUID(), name: "Max")])
    XCTAssertEqual(ProfileLinking.renaming(nora, in: stored)?.players.map(\.name), ["Nora", "Max"])
    XCTAssertNil(ProfileLinking.renaming(max, in: stored), "Max plays there without this profile")
    XCTAssertNil(ProfileLinking.renaming(ProfileIdentity(id: nora.id, name: "MAX"), in: stored), "two people called Max")
  }

  func testNames() {
    XCTAssertNil(ProfileLinking.normalizedName("  \n"))
    XCTAssertEqual(ProfileLinking.normalizedName(" Nora "), "Nora")
    XCTAssertEqual(ProfileLinking.normalizedName(String(repeating: "a", count: 40))?.count, 24)
    XCTAssertTrue(ProfileLinking.isNameTaken("nora", in: [nora, max]))
    XCTAssertFalse(ProfileLinking.isNameTaken("nora", in: [nora, max], excluding: nora.id))
  }

  func testAppearanceSuggestionsStayDifferent() {
    var used: [PlayerAppearance] = []
    for _ in 0..<PlayerAvatar.allCases.count {
      used.append(.suggestion(avoiding: used))
    }
    XCTAssertEqual(Set(used.compactMap(\.avatar)).count, PlayerAvatar.allCases.count)
    XCTAssertEqual(Set(used.prefix(6).map(\.color)).count, 6)
    XCTAssertEqual(Set((0..<6).map { PlayerAppearance.guest(seatIndex: $0).color }).count, 6)
  }
}

final class TableDraftTests: XCTestCase {
  private let nora = ProfileIdentity(id: UUID(), name: "Nora")
  private let max = ProfileIdentity(id: UUID(), name: "Max")

  func testSeatsProfilesAndGuests() {
    var table = TableDraft()
    XCTAssertFalse(table.isPlayable)
    XCTAssertNil(table.dealerID)
    table.add(nora)
    table.add(nora)
    XCTAssertEqual(table.addGuest(named: " nora"), .taken)
    XCTAssertEqual(table.addGuest(named: " "), .empty)
    XCTAssertNil(table.addGuest(named: "Max"))
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "Max"])
    XCTAssertTrue(table.isPlayable)

    table.add(max)
    XCTAssertEqual(table.seats.map(\.profileId), [nora.id, max.id], "the guest Max becomes the profile Max")
  }

  func testTheComputerFillsOpenSeatsAndMakesRoomAgain() throws {
    var table = TableDraft()
    table.addComputer()
    table.addComputer()
    XCTAssertFalse(table.isPlayable, "somebody has to play")
    table.add(nora)
    XCTAssertTrue(table.isPlayable)
    XCTAssertTrue(table.isSolo)
    XCTAssertTrue(table.isAgainstComputer)
    XCTAssertEqual(Set(table.seats.map(\.name)).count, 3)

    table.openComputerSeats()
    XCTAssertEqual(table.openSeatIDs.count, 2)
    XCTAssertFalse(table.isSolo)
    XCTAssertFalse(table.seats.contains(where: \.isComputer))
    table.giveOpenSeatsToComputer()
    XCTAssertTrue(table.isSolo)
    XCTAssertEqual(table.seats.map(\.isComputer), [true, true, false])

    table.add(max)
    XCTAssertFalse(table.isSolo, "two people need two phones")
    table.removeComputers()
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "Max"])
  }

  func testRepeatingATableKeepsTheComputer() throws {
    var table = TableDraft()
    table.add(nora)
    table.addComputer()
    let game = try Game(id: UUID(), name: "Solo", mode: .cardPlay, players: table.seats)
    XCTAssertEqual(TableDraft(repeating: game).seats.map(\.isComputer), [false, true])
  }

  func testAtMostSixSeats() {
    var table = TableDraft()
    for index in 0..<8 {
      _ = table.addGuest(named: "P\(index)")
    }
    table.add(nora)
    XCTAssertEqual(table.seats.count, 6)
    XCTAssertTrue(table.isFull)
  }

  func testMovingSeatsKeepsTheDealer() {
    var table = TableDraft()
    table.add(nora)
    table.add(max)
    _ = table.addGuest(named: "Tom")
    let noraSeat = table.seats[0].id
    XCTAssertEqual(table.dealerID, noraSeat)
    XCTAssertFalse(table.canMove(noraSeat, by: -1))
    table.move(noraSeat, by: 1)
    XCTAssertEqual(table.seats.map(\.name), ["Max", "Nora", "Tom"])
    XCTAssertEqual(table.dealerID, noraSeat)
    table.setDealer(table.seats[2].id)
    table.remove(table.seats[2].id)
    XCTAssertEqual(table.dealerID, table.seats[0].id, "a removed dealer falls back to the first seat")
  }

  func testDraggingASeatOntoAnotherShiftsTheOnesBetween() {
    var table = TableDraft()
    for name in ["Nora", "Max", "Lea", "Tom"] {
      _ = table.addGuest(named: name)
    }
    let noraSeat = table.seats[0].id
    table.move(noraSeat, toSeatAt: 2)
    XCTAssertEqual(table.seats.map(\.name), ["Max", "Lea", "Nora", "Tom"])
    table.move(noraSeat, toSeatAt: 2)
    XCTAssertEqual(table.seats.map(\.name), ["Max", "Lea", "Nora", "Tom"], "already there")
    table.move(noraSeat, toSeatAt: 4)
    XCTAssertEqual(table.seats.map(\.name), ["Max", "Lea", "Nora", "Tom"], "no such seat")
    table.move(table.seats[3].id, toSeatAt: 0)
    XCTAssertEqual(table.seats.map(\.name), ["Tom", "Max", "Lea", "Nora"])
    XCTAssertEqual(table.dealerID, noraSeat, "the dealer moves along")
  }

  func testTableOfARunningGame() throws {
    let players = ["Nora", "Max", "Lea"].map { Player(id: UUID(), name: $0) }
    var game = try Game(id: UUID(), name: "Test", mode: .singlePhone, players: players, rules: GameRules())
    try game.apply(.startNewGame(startingDealer: players[1].id))
    var table = TableDraft(running: game)
    XCTAssertEqual(table.seats, players)
    XCTAssertEqual(table.dealerID, players[1].id)
    XCTAssertNil(table.arrangeCommand(for: game), "nothing changed")

    table.move(players[2].id, toSeatAt: 0)
    let order = [players[2].id, players[0].id, players[1].id]
    XCTAssertEqual(table.arrangeCommand(for: game), .arrangeTable(playerOrder: order, dealer: players[1].id))
    table.setDealer(players[0].id)
    try game.apply(try XCTUnwrap(table.arrangeCommand(for: game)))
    XCTAssertEqual(game.players.map(\.name), ["Lea", "Nora", "Max"])
    XCTAssertEqual(game.currentRound?.dealer, players[0].id)
    XCTAssertNil(table.arrangeCommand(for: game))
  }

  func testOpenSeatsAreNamedAfterTheirPlace() {
    var table = TableDraft()
    table.addOpenSeat()
    table.add(nora)
    table.addOpenSeat()
    table.move(table.seats[0].id, by: 1)
    XCTAssertEqual(table.players { "Player \($0)" }.map(\.name), ["Nora", "Player 2", "Player 3"])
    table.removeOpenSeats()
    XCTAssertEqual(table.seats.map(\.name), ["Nora"])
    XCTAssertTrue(table.openSeatIDs.isEmpty)
  }

  func testRematchPassesTheFirstDeal() throws {
    let players = [Player(id: UUID(), name: "Nora", profileId: nora.id), Player(id: UUID(), name: "Tom")]
    var game = try Game(id: UUID(), name: "Friday", mode: .singlePhone, players: players)
    try game.apply(.startNewGame(startingDealer: players[1].id))
    let table = TableDraft(repeating: game)
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "Tom"])
    XCTAssertEqual(table.seats.map(\.profileId), [nora.id, nil])
    XCTAssertEqual(table.dealerID, table.seats[0].id)
    XCTAssertTrue(Set(table.seats.map(\.id)).isDisjoint(with: players.map(\.id)))
  }
}
