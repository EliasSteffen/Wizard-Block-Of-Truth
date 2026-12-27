import Foundation
import SwiftData

/// A person who plays regularly. Games point to it with `Player.profileId`; the statistics are computed from those games.
@Model
final class PlayerProfileEntity {
  @Attribute(.unique) var id: UUID
  var name: String
  /// `PlayerAvatar.rawValue`
  var avatarRaw: String
  /// `PlayerColor.rawValue`
  var colorRaw: String
  var createdAt: Date

  init(id: UUID = UUID(), name: String, avatar: PlayerAvatar, color: PlayerColor, createdAt: Date = .now) {
    self.id = id
    self.name = name
    self.avatarRaw = avatar.rawValue
    self.colorRaw = color.rawValue
    self.createdAt = createdAt
  }

  var profile: PlayerProfile {
    PlayerProfile(
      id: id,
      name: name,
      avatar: PlayerAvatar(rawValue: avatarRaw) ?? .hat,
      color: PlayerColor(rawValue: colorRaw) ?? .violet
    )
  }
}
