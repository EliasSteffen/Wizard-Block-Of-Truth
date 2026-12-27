import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

struct PlayerProfile: Identifiable, Hashable, Sendable {
  let id: UUID
  var name: String
  var avatar: PlayerAvatar
  var color: PlayerColor

  var identity: ProfileIdentity { ProfileIdentity(id: id, name: name) }
  var appearance: PlayerAppearance { PlayerAppearance(avatar: avatar, color: color) }
}

/// All player profiles of this device, for every view that draws a player (`\.profileDirectory`).
struct ProfileDirectory: Equatable, Sendable {
  /// Sorted by name.
  let profiles: [PlayerProfile]

  init(_ profiles: [PlayerProfile] = []) {
    self.profiles = profiles.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  var identities: [ProfileIdentity] { profiles.map(\.identity) }

  subscript(id: UUID?) -> PlayerProfile? {
    guard let id else { return nil }
    return profiles.first { $0.id == id }
  }

  /// The profile's picture, or initial and seat color of a guest.
  func appearance(of player: Player, among players: [Player]) -> PlayerAppearance {
    if let profile = self[player.profileId] { return profile.appearance }
    return .guest(seatIndex: players.firstIndex { $0.id == player.id } ?? 0)
  }
}

private struct ProfileDirectoryKey: EnvironmentKey {
  static let defaultValue = ProfileDirectory()
}

extension EnvironmentValues {
  var profileDirectory: ProfileDirectory {
    get { self[ProfileDirectoryKey.self] }
    set { self[ProfileDirectoryKey.self] = newValue }
  }
}
