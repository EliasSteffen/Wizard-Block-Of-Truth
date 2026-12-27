import Foundation
import SwiftData
#if canImport(WizardDomain)
import WizardDomain
#endif

extension Notification.Name {
  /// Stored games were changed without the `GameStore` that may have them open (names or profile links of players).
  /// `object` is a `Set<UUID>` with the game ids.
  static let storedGamesDidChange = Notification.Name("WizardApp.storedGamesDidChange")
}

/// Creates, changes and deletes player profiles and keeps the stored games in step.
///
/// The hosted multi-phone game is left out (`excludedGameID`): its session owns the data, so the caller passes the
/// change on to `MultiplayerCoordinator`.
@MainActor
struct ProfileLibrary {
  let modelContext: ModelContext
  var excludedGameID: UUID?

  func entities() throws -> [PlayerProfileEntity] {
    try modelContext.fetch(FetchDescriptor<PlayerProfileEntity>(sortBy: [SortDescriptor(\.createdAt)]))
  }

  func identities() throws -> [ProfileIdentity] {
    try entities().map(\.profile.identity)
  }

  /// Stored games in which someone called `name` played and is not linked to a profile yet.
  func unlinkedGameCount(named name: String) throws -> Int {
    let probe = ProfileIdentity(id: UUID(), name: name)
    let known = Set(try identities().map(\.id))
    return try storedGames().filter { ProfileLinking.linking(probe, in: $0.game, knownProfileIds: known) != nil }.count
  }

  @discardableResult
  func create(
    name: String,
    avatar: PlayerAvatar,
    color: PlayerColor,
    linkingPastGames: Bool
  ) throws -> PlayerProfile {
    let entity = PlayerProfileEntity(name: name, avatar: avatar, color: color)
    modelContext.insert(entity)
    try modelContext.save()
    let profile = entity.profile
    if linkingPastGames {
      try linkPastGames(to: profile.identity)
    }
    return profile
  }

  /// Changes a profile. A new name also replaces the old one in every game the profile played.
  func update(_ profile: PlayerProfile, linkingPastGames: Bool = false) throws {
    guard let entity = try entities().first(where: { $0.id == profile.id }) else { return }
    let isRenamed = entity.name != profile.name
    entity.name = profile.name
    entity.avatarRaw = profile.avatar.rawValue
    entity.colorRaw = profile.color.rawValue
    if isRenamed {
      try changeStoredGames { ProfileLinking.renaming(profile.identity, in: $0) }
    }
    try modelContext.save()
    if linkingPastGames {
      try linkPastGames(to: profile.identity)
    }
  }

  /// Deletes a profile. Its games stay, with the name the player had.
  func delete(_ profileId: UUID) throws {
    guard let entity = try entities().first(where: { $0.id == profileId }) else { return }
    modelContext.delete(entity)
    try modelContext.save()
  }

  // MARK: - Stored games

  private struct StoredGame {
    let entity: GameSnapshotEntity
    let game: Game
  }

  /// Games someone with this name played as a guest count for the profile from now on.
  private func linkPastGames(to profile: ProfileIdentity) throws {
    let known = Set(try identities().map(\.id))
    try changeStoredGames { ProfileLinking.linking(profile, in: $0, knownProfileIds: known) }
  }

  private func storedGames() throws -> [StoredGame] {
    try modelContext.fetch(FetchDescriptor<GameSnapshotEntity>())
      .filter { $0.id != excludedGameID }
      .compactMap { entity in
        (try? GameCodec.decode(entity.gameJSON)).map { StoredGame(entity: entity, game: $0) }
      }
  }

  /// Saves every game `change` returns a new version of. `updatedAt` stays, so the list of games keeps its order.
  private func changeStoredGames(_ change: (Game) -> Game?) throws {
    var changed: Set<UUID> = []
    for stored in try storedGames() {
      guard let game = change(stored.game), game != stored.game else { continue }
      stored.entity.gameJSON = try GameCodec.encode(game)
      changed.insert(game.id)
    }
    guard !changed.isEmpty else { return }
    try modelContext.save()
    NotificationCenter.default.post(name: .storedGamesDidChange, object: changed)
  }
}
