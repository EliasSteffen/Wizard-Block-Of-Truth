import Foundation
import WizardDomain

/// Who sits where in a game that is being set up (or rearranged), and who deals. Seats are in table order.
struct TableDraft: Equatable {
  static let seatLimit = 6

  enum GuestNameProblem: Equatable {
    case empty
    case taken
  }

  private(set) var seats: [Player] = []
  /// Seats kept free for whoever joins with their own phone. They get their names in `players(placeholderName:)`.
  private(set) var openSeatIDs: Set<UUID> = []
  /// The person holding this phone. Only asked for in a game with cards in the app.
  private(set) var ownSeatID: UUID?
  private var chosenDealerID: UUID?

  init(seats: [Player] = []) {
    self.seats = Array(seats.prefix(Self.seatLimit))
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

  var isFull: Bool { seats.count >= Self.seatLimit }
  var ownSeat: Player? { seats.first { $0.id == ownSeatID } }

  func isPlayable(in mode: GameMode) -> Bool {
    mode.playerCounts.contains(seats.count) && (mode != .cardPlay || ownSeat != nil)
  }

  /// One person against the computer.
  var isSolo: Bool { openSeatIDs.isEmpty && seats.count { !$0.isComputer } == 1 }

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
    renameComputer(called: profile.name)
    if let index = seats.firstIndex(where: { ProfileLinking.isSameName($0.name, profile.name) }) {
      seats[index].name = profile.name
      seats[index].profileId = profile.id
      return
    }
    guard !isFull else { return }
    seats.append(Player(id: UUID(), name: profile.name, profileId: profile.id))
  }

  /// Gives the person holding this phone their seat: the one they have already, else the one of whoever was chosen
  /// before, else a new one at the front. At a full table the last one makes room.
  mutating func sitDown(as profile: ProfileIdentity) {
    renameComputer(called: profile.name)
    let index = seats.firstIndex { $0.profileId == profile.id }
      ?? seats.firstIndex { ProfileLinking.isSameName($0.name, profile.name) }
      ?? seats.firstIndex { $0.id == ownSeatID }
    if let index {
      seats[index].name = profile.name
      seats[index].profileId = profile.id
      ownSeatID = seats[index].id
    } else {
      if isFull, let last = seats.last { remove(last.id) }
      let seat = Player(id: UUID(), name: profile.name, profileId: profile.id)
      seats.insert(seat, at: 0)
      ownSeatID = seat.id
    }
  }

  /// The own seat at a table that is set up once more: the only person there, or the one with this name.
  mutating func recognizeOwnSeat(named name: String) {
    let people = seats.filter { !$0.isComputer }
    ownSeatID = (people.count == 1 ? people.first : people.first { ProfileLinking.isSameName($0.name, name) })?.id
  }

  /// Back to a score sheet: nobody plays for the computer, and it doesn't matter who holds the phone.
  mutating func putCardsAway() {
    seats.removeAll(where: \.isComputer)
    ownSeatID = nil
  }

  /// People come first: a computer player with the name of someone who sits down takes another one.
  private mutating func renameComputer(called name: String) {
    for index in seats.indices where seats[index].isComputer && ProfileLinking.isSameName(seats[index].name, name) {
      seats[index].name = ComputerNames.next(notIn: seats)
    }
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

  /// Computer players for the seats that are missing for a game.
  mutating func fillWithComputers(upTo count: Int) {
    while seats.count < count, !isFull { addComputer() }
  }

  mutating func remove(_ seatID: UUID) {
    seats.removeAll { $0.id == seatID }
    openSeatIDs.remove(seatID)
    if ownSeatID == seatID { ownSeatID = nil }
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
