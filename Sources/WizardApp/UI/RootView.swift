import SwiftUI
import SwiftData

/// The three areas of the app. Provides the player profiles and the decoded games to every screen.
struct RootView: View {
  private enum Area: Hashable {
    case games
    case players
    case rules
  }

  @Query private var profiles: [PlayerProfileEntity]
  @Query(sort: \GameSnapshotEntity.updatedAt, order: .reverse) private var snapshots: [GameSnapshotEntity]
  @State private var archive = GameArchive()
  @State private var area = Area.games

  var body: some View {
    TabView(selection: $area) {
      GameListView()
        .tabItem { Label("UI.Tab.Games", image: "tab.games") }
        .tag(Area.games)
      PlayersView()
        .tabItem { Label("UI.Tab.Players", image: "tab.players") }
        .tag(Area.players)
      RulebookView()
        .tabItem { Label("UI.Tab.Rulebook", image: "tab.rules") }
        .tag(Area.rules)
    }
    .environment(archive)
    .environment(\.profileDirectory, ProfileDirectory(profiles.map(\.profile)))
    .task(id: sources) {
      await archive.update(from: sources)
    }
  }

  private var sources: [GameArchive.Source] {
    snapshots.map { snapshot in
      GameArchive.Source(
        id: snapshot.id,
        name: snapshot.name,
        createdAt: snapshot.createdAt,
        updatedAt: snapshot.updatedAt,
        json: snapshot.gameJSON
      )
    }
  }
}
