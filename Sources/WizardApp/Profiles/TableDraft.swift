import Foundation
import WizardDomain

/// Who sits where in a game that is being set up (or rearranged), and who deals. Seats are in table order.
struct TableDraft: Equatable {
  static let allowedPlayerCount = 2...6

  enum GuestNameProblem: Equatable {
    case empty
    case taken
  }

  private(set) var seats: [Player] = []
  /// Seats kept free for whoever joins with their own phone. They get their names in `players(placeholderName:)`.
  private(set) var openSeatIDs: Set<UUID> = []
  private var chosenDealerID: UUID?

  init(seats: [Player] = []) {
    self.seats = Array(seats.prefix(Self.allowedPlayerCount.upperBound))
  }

  /// The table of `game` again: same people in the same order, with new seat ids. The player after the last first
  /// dealer deals first.
  init(repeating game: Game) {
    self.init(seats: game.players.map { player in
      Player(id: UUID(), name: player.name, profileId: player.profileId, isComputer: player.isComputer)
    })
    if let firstDealer = game.rounds.first?.dealer,
       let index = game.players.firstIndex(where: { $0.id == firstDealer }) {
      chosenDealerID = seats[(index + 1) % seats.count].id
    }
  }

  /// The table of a running game, with its own seat ids and the dealer of the open round.
  init(running game: Game) {
    self.init(seats: game.players)
    chosenDealerID = game.currentRound?.dealer
  }

  /// What turns the table of `game` into this one; `nil` when nothing changed.
  func arrangeCommand(for game: Game) -> GameCommand? {
    guard let dealerID, dealerID != game.currentRound?.dealer || seats.map(\.id) != game.players.map(\.id)
    else { return nil }
    return .arrangeTable(playerOrder: seats.map(\.id), dealer: dealerID)
  }

  var isFull: Bool { seats.count >= Self.allowedPlayerCount.upperBound }
  var isPlayable: Bool { Self.allowedPlayerCount.contains(seats.count) && seats.contains { !$0.isComputer } }

  /// One person against the computer.
  var isSolo: Bool { openSeatIDs.isEmpty && seats.count { !$0.isComputer } == 1 }

  /// The computer has every seat that is not taken by a known person.
  var isAgainstComputer: Bool { openSeatIDs.isEmpty && seats.contains(where: \.isComputer) }

  /// The chosen first dealer, else the first seat.
  var dealerID: UUID? {
    if let chosenDealerID, seats.contains(where: { $0.id == chosenDealerID }) { return chosenDealerID }
    return seats.first?.id
  }

  func isSeated(profileId: UUID) -> Bool {
    seats.contains { $0.profileId == profileId }
  }

  /// Seats a profile. A guest with the same name becomes that profile instead of sitting there twice.
  mutating func add(_ profile: ProfileIdentity) {
    guard !isSeated(profileId: profile.id) else { return }
    if let index = seats.firstIndex(where: { ProfileLinking.isSameName($0.name, profile.name) }) {
      seats[index].name = profile.name
      seats[index].profileId = profile.id
      return
    }
    guard !isFull else { return }
    seats.append(Player(id: UUID(), name: profile.name, profileId: profile.id))
  }

  /// Seats someone without a profile.
  mutating func addGuest(named rawName: String) -> GuestNameProblem? {
    guard let name = ProfileLinking.normalizedName(rawName) else { return .empty }
    guard !seats.contains(where: { ProfileLinking.isSameName($0.name, name) }) else { return .taken }
    guard !isFull else { return nil }
    seats.append(Player(id: UUID(), name: name))
    return nil
  }

  /// Keeps a seat free for someone with their own phone.
  mutating func addOpenSeat() {
    guard !isFull else { return }
    let seat = Player(id: UUID(), name: "")
    seats.append(seat)
    openSeatIDs.insert(seat.id)
  }

  mutating func removeOpenSeats() {
    seats.removeAll { openSeatIDs.contains($0.id) }
    openSeatIDs = []
  }

  mutating func addComputer() {
    guard !isFull else { return }
    seats.append(Player(id: UUID(), name: ComputerNames.next(notIn: seats), isComputer: true))
  }

  mutating func removeComputers() {
    seats.removeAll(where: \.isComputer)
  }

  /// The computer takes the open seats; without one it gets a new seat.
  mutating func giveOpenSeatsToComputer() {
    guard !openSeatIDs.isEmpty else {
      addComputer()
      return
    }
    for index in seats.indices where openSeatIDs.contains(seats[index].id) {
      seats[index].name = ComputerNames.next(notIn: seats)
      seats[index].isComputer = true
    }
    openSeatIDs = []
  }

  /// Opens the seats of the computer for people; without one there is a new open seat.
  mutating func openComputerSeats() {
    guard seats.contains(where: \.isComputer) else {
      addOpenSeat()
      return
    }
    for index in seats.indices where seats[index].isComputer {
      seats[index].name = ""
      seats[index].isComputer = false
      openSeatIDs.insert(seats[index].id)
    }
  }

  mutating func remove(_ seatID: UUID) {
    seats.removeAll { $0.id == seatID }
    openSeatIDs.remove(seatID)
  }

  /// The seats as players of a game; open seats are called after their number ("Player 3").
  func players(placeholderName: (_ seatNumber: Int) -> String) -> [Player] {
    seats.enumerated().map { index, seat in
      guard openSeatIDs.contains(seat.id) else { return seat }
      var player = seat
      player.name = placeholderName(index + 1)
      return player
    }
  }

  mutating func setDealer(_ seatID: UUID) {
    chosenDealerID = seatID
  }

  func canMove(_ seatID: UUID, by offset: Int) -> Bool {
    guard let index = seats.firstIndex(where: { $0.id == seatID }) else { return false }
    return offset != 0 && seats.indices.contains(index + offset)
  }

  mutating func move(_ seatID: UUID, by offset: Int) {
    guard canMove(seatID, by: offset), let index = seats.firstIndex(where: { $0.id == seatID }) else { return }
    // The dealer stays the same person, also when the first seat was only the default.
    chosenDealerID = dealerID
    seats.insert(seats.remove(at: index), at: index + offset)
  }

  /// Takes the place of the seat at `index`; the ones in between move up.
  mutating func move(_ seatID: UUID, toSeatAt index: Int) {
    guard let current = seats.firstIndex(where: { $0.id == seatID }) else { return }
    move(seatID, by: index - current)
  }
}
