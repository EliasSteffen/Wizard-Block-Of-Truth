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
    XCTAssertFalse(table.isPlayable(in: .singlePhone))
    XCTAssertNil(table.dealerID)
    table.add(nora)
    table.add(nora)
    XCTAssertEqual(table.addGuest(named: " nora"), .taken)
    XCTAssertEqual(table.addGuest(named: " "), .empty)
    XCTAssertNil(table.addGuest(named: "Max"))
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "Max"])
    XCTAssertTrue(table.isPlayable(in: .singlePhone))

    table.add(max)
    XCTAssertEqual(table.seats.map(\.profileId), [nora.id, max.id], "the guest Max becomes the profile Max")
  }

  func testADigitalGameNeedsThreePlayersAndSomebodyWithThisPhone() {
    var table = TableDraft()
    table.fillWithComputers(upTo: 3)
    XCTAssertFalse(table.isPlayable(in: .cardPlay), "somebody has to play")

    table = TableDraft()
    table.sitDown(as: nora)
    XCTAssertTrue(table.isSolo)
    table.addComputer()
    XCTAssertFalse(table.isPlayable(in: .cardPlay), "two are not enough")
    table.fillWithComputers(upTo: 3)
    XCTAssertTrue(table.isPlayable(in: .cardPlay))
    XCTAssertEqual(table.seats.map(\.isComputer), [false, true, true])
    XCTAssertEqual(Set(table.seats.map(\.name)).count, 3)
    table.fillWithComputers(upTo: 3)
    XCTAssertEqual(table.seats.count, 3)

    table.add(max)
    XCTAssertFalse(table.isSolo, "two people need two phones")
    table.putCardsAway()
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "Max"])
    XCTAssertNil(table.ownSeat)
    XCTAssertTrue(table.isPlayable(in: .singlePhone))
  }

  func testWhoeverHoldsThePhoneHasOneSeat() {
    var table = TableDraft()
    table.sitDown(as: nora)
    table.addOpenSeat()
    let seat = table.ownSeatID
    table.sitDown(as: max)
    XCTAssertEqual(table.ownSeatID, seat, "not Nora after all: Max gets the seat")
    XCTAssertEqual(table.seats.map(\.name), ["Max", ""])

    table.add(nora)
    table.sitDown(as: nora)
    XCTAssertEqual(table.seats.map(\.name), ["Max", "", "Nora"], "both are at the table already")
    XCTAssertEqual(table.ownSeat?.profileId, nora.id)
    table.remove(table.seats[2].id)
    XCTAssertNil(table.ownSeatID)
  }

  func testSittingDownAtAFullTable() {
    var table = TableDraft()
    for index in 0..<6 { _ = table.addGuest(named: "P\(index)") }
    table.sitDown(as: nora)
    XCTAssertEqual(table.seats.map(\.name), ["Nora", "P0", "P1", "P2", "P3", "P4"])
    XCTAssertEqual(table.ownSeat?.name, "Nora")
  }

  func testAComputerGivesItsNameAway() {
    var table = TableDraft()
    table.sitDown(as: nora)
    table.fillWithComputers(upTo: 3)
    let merlin = ProfileIdentity(id: UUID(), name: table.seats[1].name)
    table.add(merlin)
    XCTAssertEqual(table.seats.map(\.isComputer), [false, true, true, false])
    XCTAssertEqual(table.seats[3].profileId, merlin.id)
    XCTAssertEqual(Set(table.seats.map(\.name)).count, 4)
  }

  func testRepeatingADigitalTable() throws {
    var table = TableDraft()
    table.sitDown(as: nora)
    table.fillWithComputers(upTo: 3)
    var solo = TableDraft(repeating: try Game(id: UUID(), name: "Solo", mode: .cardPlay, players: table.seats))
    XCTAssertEqual(solo.seats.map(\.isComputer), [false, true, true])
    solo.recognizeOwnSeat(named: "")
    XCTAssertEqual(solo.ownSeat?.name, "Nora", "nobody else plays there")

    table.add(max)
    var friends = TableDraft(repeating: try Game(id: UUID(), name: "Both", mode: .cardPlay, players: table.seats))
    friends.recognizeOwnSeat(named: "max")
    XCTAssertEqual(friends.ownSeat?.name, "Max")
    friends.recognizeOwnSeat(named: "Lea")
    XCTAssertNil(friends.ownSeat, "has to be asked")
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
