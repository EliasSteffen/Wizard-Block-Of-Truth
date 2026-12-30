import Foundation
import Observation
import WizardDomain

/// All stored games, decoded once for everything that looks across games: the list, statistics and forecasts.
/// `RootView` keeps it in step with the stored snapshots.
@MainActor
@Observable
final class GameArchive {
  /// What is stored of a game.
  struct Source: Equatable, Sendable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var json: Data
  }

  struct Entry: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    /// `nil` when the stored data can't be read.
    var game: Game?
  }

  /// Last changed first.
  private(set) var entries: [Entry] = []
  private(set) var isLoaded = false

  /// Oldest first, the order `PlayerStatistics` expects. Games against the computer don't count.
  var gamesByAge: [Game] {
    entries.sorted { $0.createdAt < $1.createdAt }
      .compactMap(\.game)
      .filter { !$0.players.contains(where: \.isComputer) }
  }

  /// Computed once per change of the stored games.
  func statistics(of profileId: UUID) -> PlayerStatistics {
    let games = gamesByAge
    if let known = statistics[profileId] { return known }
    let result = PlayerStatistics(profileId: profileId, games: games)
    statistics[profileId] = result
    return result
  }

  /// Reads the games in the background; only those that changed are decoded again.
  func update(from sources: [Source]) async {
    var games: [UUID: Game] = [:]
    var changed: [Source] = []
    for source in sources {
      if let known = decoded[source.id], known.json == source.json {
        games[source.id] = known.game
      } else {
        changed.append(source)
      }
    }
    if !changed.isEmpty {
      let results = await Self.decode(changed)
      guard !Task.isCancelled else { return }
      for (source, game) in zip(changed, results) {
        decoded[source.id] = (source.json, game)
        games[source.id] = game
      }
    }
    entries = sources.map { source in
      Entry(
        id: source.id,
        name: source.name,
        createdAt: source.createdAt,
        updatedAt: source.updatedAt,
        game: games[source.id]
      )
    }
    statistics = [:]
    isLoaded = true
  }

  @ObservationIgnored private var decoded: [UUID: (json: Data, game: Game?)] = [:]

  @ObservationIgnored private var statistics: [UUID: PlayerStatistics] = [:]

  private nonisolated static func decode(_ sources: [Source]) async -> [Game?] {
    await Task.detached(priority: .userInitiated) {
      sources.map { try? GameCodec.decode($0.json) }
    }.value
  }
}
