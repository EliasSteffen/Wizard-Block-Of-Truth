import Foundation

/// Picture of a player profile. The raw value is stored; the picture is the asset `avatar.<rawValue>`.
enum PlayerAvatar: String, CaseIterable, Codable, Hashable, Sendable {
  case owl
  case cat
  case fox
  case raven
  case toad
  case dragon
  case moon
  case star
  case hat
  case orb
  case potion
  case mushroom

  var assetName: String { "avatar.\(rawValue)" }
}

/// Background color of a player's hexagon. The raw value is stored; the colors are in `WizardColor`.
enum PlayerColor: String, CaseIterable, Codable, Hashable, Sendable {
  case cyan
  case magenta
  case amber
  case violet
  case green
  case ember
}

/// How a player is drawn: a profile's picture, or the initial of a guest without a profile.
struct PlayerAppearance: Hashable, Sendable {
  /// `nil`: show the initial.
  var avatar: PlayerAvatar?
  var color: PlayerColor

  /// A picture and color that no profile in `used` has yet (pictures first, then colors).
  static func suggestion(avoiding used: [PlayerAppearance]) -> PlayerAppearance {
    let usedAvatars = used.compactMap(\.avatar)
    let usedColors = used.map(\.color)
    return PlayerAppearance(
      avatar: leastUsed(PlayerAvatar.allCases, in: usedAvatars),
      color: leastUsed(PlayerColor.allCases, in: usedColors)
    )
  }

  /// A guest at seat `index` (0-based): each seat of a table has its own color.
  static func guest(seatIndex index: Int) -> PlayerAppearance {
    let colors = PlayerColor.allCases
    return PlayerAppearance(avatar: nil, color: colors[max(0, index) % colors.count])
  }

  private static func leastUsed<Value: Hashable>(_ values: [Value], in used: [Value]) -> Value {
    let counts = Dictionary(used.map { ($0, 1) }, uniquingKeysWith: +)
    var best = values[0]
    for value in values where counts[value, default: 0] < counts[best, default: 0] {
      best = value
    }
    return best
  }
}
