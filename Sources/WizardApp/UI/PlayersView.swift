import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Everyone with a profile, ranked by what they did across all games.
struct PlayersView: View {
  private enum Ranking: Hashable {
    case betsHit
    case wins
    case averageScore
  }

  private struct RankedPlayer: Identifiable {
    let profile: PlayerProfile
    let statistics: PlayerStatistics
    let value: Double?
    /// Equal values share a rank; `nil` without a value.
    var rank: Int?

    var id: UUID { profile.id }
  }

  /// Someone who played as a guest and could get a profile.
  private struct KnownGuest: Identifiable {
    var name: String
    var games: Int

    var id: String { name.lowercased() }
  }

  private struct Editor: Identifiable {
    let id = UUID()
    var name = ""
  }

  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles
  @Environment(GameArchive.self) private var archive

  @State private var ranking = Ranking.betsHit
  @State private var editor: Editor?

  private static let maximumGuestSuggestions = 6

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if profiles.profiles.isEmpty {
            WizardEmptyState(
              illustration: "scene.emptyPlayers",
              title: "UI.Players.Empty.Title",
              message: "UI.Players.Empty.Description"
            ) {
              Button("UI.Players.New") { editor = Editor() }
                .buttonStyle(.wizardCompact)
            }
          } else {
            WizardSegments(
              "UI.Players.Ranking.Title",
              selection: $ranking,
              options: [
                (.betsHit, "UI.Players.Ranking.BetsHit"),
                (.wins, "UI.Players.Ranking.Wins"),
                (.averageScore, "UI.Players.Ranking.AverageScore"),
              ]
            )
            LazyVStack(spacing: 4) {
              ForEach(rankedPlayers) { player in
                NavigationLink(value: player.id) {
                  row(player)
                }
              }
            }
          }
          guestSuggestions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .buttonStyle(.plain)
      }
      .wizardBackground()
      .navigationTitle("UI.Tab.Players")
      .toolbarTitleDisplayMode(.inlineLarge)
      .navigationDestination(for: UUID.self) { PlayerProfileView(profileId: $0) }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            editor = Editor()
          } label: {
            Label("UI.Players.New", systemImage: "plus")
          }
        }
      }
    }
    .sheet(item: $editor) { editor in
      ProfileEditorView(suggestedName: editor.name)
    }
  }

  // MARK: - Ranking

  private var rankedPlayers: [RankedPlayer] {
    let players = profiles.profiles
      .map { profile in
        let statistics = archive.statistics(of: profile.id)
        return RankedPlayer(profile: profile, statistics: statistics, value: value(of: statistics))
      }
      .sorted { ($0.value ?? -.infinity) > ($1.value ?? -.infinity) }
    return players.map { player in
      guard let value = player.value else { return player }
      var ranked = player
      ranked.rank = 1 + players.filter { ($0.value ?? -.infinity) > value }.count
      return ranked
    }
  }

  private func value(of statistics: PlayerStatistics) -> Double? {
    switch ranking {
    case .betsHit:
      return statistics.hitRate
    case .wins:
      return statistics.finishedGames == 0 ? nil : Double(statistics.wins)
    case .averageScore:
      return statistics.averageScore
    }
  }

  private func row(_ player: RankedPlayer) -> some View {
    HStack(spacing: 12) {
      Text(verbatim: player.rank.map(String.init) ?? "–")
        .font(WizardFont.section)
        .foregroundStyle(player.rank == 1 ? WizardColor.amber : WizardColor.muted)
        .frame(minWidth: 22)
      PlayerAvatarView(appearance: player.profile.appearance, name: player.profile.name, size: 46)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: player.profile.name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        Text(verbatim: StatisticsTexts.record(of: player.statistics))
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 0) {
        Text(verbatim: valueText(player.value))
          .font(WizardFont.score)
          .foregroundStyle(WizardColor.text)
        Text(valueCaption)
          .font(.caption)
          .foregroundStyle(WizardColor.muted)
      }
    }
    .padding(.vertical, 8)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private func valueText(_ value: Double?) -> String {
    guard let value else { return "–" }
    return ranking == .betsHit ? StatisticsTexts.percent(value) : StatisticsTexts.whole(value)
  }

  private var valueCaption: LocalizedStringKey {
    switch ranking {
    case .betsHit:
      return "UI.Players.Value.BetsHit"
    case .wins:
      return "UI.Players.Value.Wins"
    case .averageScore:
      return "UI.Players.Value.AverageScore"
    }
  }

  // MARK: - Guests

  @ViewBuilder
  private var guestSuggestions: some View {
    let guests = knownGuests
    if !guests.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        SectionTitle("UI.Players.Guests.Title")
        Text("UI.Players.Guests.Description")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
        ForEach(guests) { guest in
          Button {
            editor = Editor(name: guest.name)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WizardColor.accent)
                .accessibilityHidden(true)
              Text(verbatim: guest.name)
                .font(.headline)
                .foregroundStyle(WizardColor.text)
              Spacer(minLength: 8)
              Text(verbatim: StatisticsTexts.games(guest.games))
                .font(.footnote)
                .foregroundStyle(WizardColor.muted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
          }
        }
      }
      .padding(.top, 8)
    }
  }

  /// Names in the stored games without a profile, most games first.
  private var knownGuests: [KnownGuest] {
    var guests: [String: KnownGuest] = [:]
    for game in archive.gamesByAge where game.rounds.contains(where: \.isFinalized) {
      for (index, player) in game.players.enumerated()
      where profiles[player.profileId] == nil
        && !PlayerNaming.isPlaceholderName(player.name, playerNumber: index + 1)
        && !ProfileLinking.isNameTaken(player.name, in: profiles.identities) {
        guests[player.name.lowercased(), default: KnownGuest(name: player.name, games: 0)].games += 1
      }
    }
    return Array(
      guests.values
        .sorted { $0.games != $1.games ? $0.games > $1.games : $0.name < $1.name }
        .prefix(Self.maximumGuestSuggestions)
    )
  }
}

/// Numbers of the statistics as text.
enum StatisticsTexts {
  static func percent(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0)).locale(AppText.locale))
  }

  static func whole(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0)).locale(AppText.locale))
  }

  static func games(_ count: Int) -> String {
    count == 1
      ? AppText.string("UI.Statistics.Games.One", fallback: "1 game")
      : AppText.format("UI.Statistics.Games.Many", fallback: "%lld games", count)
  }

  static func wins(_ count: Int) -> String {
    count == 1
      ? AppText.string("UI.Statistics.Wins.One", fallback: "1 win")
      : AppText.format("UI.Statistics.Wins.Many", fallback: "%lld wins", count)
  }

  /// "12 games · 5 wins"
  static func record(of statistics: PlayerStatistics) -> String {
    guard statistics.games > 0 else {
      return AppText.string("UI.Statistics.NoGames", fallback: "No games yet")
    }
    return "\(games(statistics.games)) · \(wins(statistics.wins))"
  }
}
