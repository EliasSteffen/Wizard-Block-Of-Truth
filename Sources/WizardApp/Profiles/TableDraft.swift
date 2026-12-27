import Foundation
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Who sits where in a game that is being set up, and who deals first. Seats are in table order.
struct TableDraft: Equatable {
  static let allowedPlayerCount = 2...6

  enum GuestNameProblem: Equatable {
    case empty
    case taken
  }

  private(set) var seats: [Player] = []
  private var chosenDealerID: UUID?

  init(seats: [Player] = []) {
    self.seats = Array(seats.prefix(Self.allowedPlayerCount.upperBound))
  }

  /// The table of `game` again: same people in the same order, with new seat ids. The player after the last first
  /// dealer deals first.
  init(repeating game: Game) {
    self.init(seats: game.players.map { Player(id: UUID(), name: $0.name, profileId: $0.profileId) })
    if let firstDealer = game.rounds.first?.dealer,
       let index = game.players.firstIndex(where: { $0.id == firstDealer }) {
      chosenDealerID = seats[(index + 1) % seats.count].id
    }
  }

  var isFull: Bool { seats.count >= Self.allowedPlayerCount.upperBound }
  var isPlayable: Bool { Self.allowedPlayerCount.contains(seats.count) }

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

  mutating func remove(_ seatID: UUID) {
    seats.removeAll { $0.id == seatID }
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
}
