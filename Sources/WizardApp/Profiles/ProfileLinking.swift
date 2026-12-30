import Foundation
import WizardDomain

/// The part of a player profile that decides which seats belong to it.
struct ProfileIdentity: Hashable, Sendable, Identifiable {
  var id: UUID
  var name: String
}

/// Connects seats in games (`Player.profileId`) with the player profiles on this device.
///
/// A link to a profile this device doesn't have counts as no link: the profile was deleted, or the game came from
/// another phone, whose profiles have their own ids.
enum ProfileLinking {
  static let maxNameLength = 24

  static func isSameName(_ lhs: String, _ rhs: String) -> Bool {
    trimmed(lhs).caseInsensitiveCompare(trimmed(rhs)) == .orderedSame
  }

  /// The name to store, or `nil` when it is empty.
  static func normalizedName(_ raw: String) -> String? {
    let name = trimmed(raw)
    return name.isEmpty ? nil : String(name.prefix(maxNameLength))
  }

  /// Another profile (not `excluded`) already has this name. Names are unique, because they are how games of other
  /// phones and older games find their player.
  static func isNameTaken(_ name: String, in profiles: [ProfileIdentity], excluding excluded: UUID? = nil) -> Bool {
    profiles.contains { $0.id != excluded && isSameName($0.name, name) }
  }

  /// The game with the seat named like `profile` linked to it; `nil` when there is nothing to link (no such name, the
  /// profile already has a seat, or the seat belongs to another known profile).
  static func linking(
    _ profile: ProfileIdentity,
    in game: Game,
    knownProfileIds: Set<UUID>
  ) -> Game? {
    guard !game.players.contains(where: { $0.profileId == profile.id }) else { return nil }
    let seat = game.players.first { player in
      !player.isComputer && isSameName(player.name, profile.name) && !isKnown(player.profileId, in: knownProfileIds)
    }
    guard let seat else { return nil }
    var linked = game
    linked.linkPlayer(seat.id, toProfile: profile.id)
    return linked
  }

  /// The game with the new name of `profile` on its seat; `nil` when the profile doesn't play in it or someone else at
  /// the table already has that name.
  static func renaming(_ profile: ProfileIdentity, in game: Game) -> Game? {
    guard let index = game.players.firstIndex(where: { $0.profileId == profile.id }),
          !game.players.contains(where: { $0.profileId != profile.id && isSameName($0.name, profile.name) })
    else { return nil }
    var renamed = game
    renamed.players[index].name = profile.name
    return renamed
  }

  /// Seat id → profile id for every seat without a known link whose name is the name of a profile that has no seat yet.
  static func automaticLinks(for players: [Player], profiles: [ProfileIdentity]) -> [UUID: UUID] {
    let known = Set(profiles.map(\.id))
    var taken = Set(players.compactMap(\.profileId)).intersection(known)
    var links: [UUID: UUID] = [:]
    for player in players where !player.isComputer && !isKnown(player.profileId, in: known) {
      guard let match = profiles.first(where: { !taken.contains($0.id) && isSameName($0.name, player.name) })
      else { continue }
      links[player.id] = match.id
      taken.insert(match.id)
    }
    return links
  }

  /// A game from another phone with its links replaced by this phone's profiles (matched by name).
  static func relinked(_ game: Game, profiles: [ProfileIdentity]) -> Game {
    let known = Set(profiles.map(\.id))
    var result = game
    for player in game.players where player.profileId != nil && !isKnown(player.profileId, in: known) {
      result.linkPlayer(player.id, toProfile: nil)
    }
    for (seat, profileId) in automaticLinks(for: result.players, profiles: profiles) {
      result.linkPlayer(seat, toProfile: profileId)
    }
    return result
  }

  private static func isKnown(_ profileId: UUID?, in known: Set<UUID>) -> Bool {
    profileId.map(known.contains) ?? false
  }

  private static func trimmed(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
