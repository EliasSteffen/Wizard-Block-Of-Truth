import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// What one person did across all games.
struct PlayerProfileView: View {
  let profileId: UUID

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles
  @Environment(GameArchive.self) private var archive

  @State private var isEditing = false

  private static let recentGameCount = 5

  var body: some View {
    ScrollView {
      if let profile = profiles[profileId] {
        content(profile: profile, statistics: archive.statistics(of: profileId))
          .padding(16)
      }
    }
    .wizardBackground()
    .inlineNavigationTitle()
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          isEditing = true
        } label: {
          Label("UI.Common.Edit", systemImage: "pencil")
        }
      }
    }
    .sheet(isPresented: $isEditing) {
      ProfileEditorView(profile: profiles[profileId], onDeleted: { dismiss() })
    }
  }

  private func content(profile: PlayerProfile, statistics: PlayerStatistics) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 16) {
        PlayerAvatarView(appearance: profile.appearance, name: profile.name, size: 88)
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: profile.name)
            .font(WizardFont.hero)
            .foregroundStyle(WizardColor.text)
            .accessibilityAddTraits(.isHeader)
          if let firstGame {
            Text(
              verbatim: AppText.format(
                "UI.Profile.Since",
                fallback: "Playing since %@",
                firstGame.formatted(Date.FormatStyle().day().month(.wide).year().locale(locale))
              )
            )
            .font(.subheadline)
            .foregroundStyle(WizardColor.muted)
          }
        }
      }

      if statistics.rounds == 0 {
        WizardNote(
          text: AppText.string(
            "UI.Profile.Empty",
            fallback: "Statistics appear here after the first round someone plays with this profile."
          ),
          glyph: "bid",
          tint: WizardColor.accent
        )
      } else {
        tiles(statistics)
        HandSizeChart(statistics: statistics)
        habits(of: profile, statistics)
        recentGames(statistics)
        opponents(statistics)
      }
    }
  }

  /// Start of the first stored game with this profile.
  private var firstGame: Date? {
    archive.entries
      .filter { entry in entry.game?.players.contains { $0.profileId == profileId } ?? false }
      .map(\.createdAt)
      .min()
  }

  // MARK: - Tiles

  private func tiles(_ statistics: PlayerStatistics) -> some View {
    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
      tile(
        "\(statistics.wins)",
        caption: AppText.format(
          "UI.Profile.Tile.Wins",
          fallback: "wins in %lld finished games",
          statistics.finishedGames
        )
      )
      tile(
        statistics.averageScore.map(StatisticsTexts.whole) ?? "–",
        caption: AppText.string("UI.Players.Value.AverageScore", fallback: "points per game")
      )
      tile(
        statistics.hitRate.map(StatisticsTexts.percent) ?? "–",
        caption: AppText.string("UI.Profile.Tile.HitRate", fallback: "bets exactly right")
      )
      tile(
        "\(statistics.longestHitStreak)",
        caption: AppText.string("UI.Profile.Tile.Streak", fallback: "hits in a row at best")
      )
    }
  }

  private func tile(_ value: String, caption: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: value)
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
      Text(verbatim: caption)
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .wizardCard(padding: 14)
    .accessibilityElement(children: .combine)
  }

  // MARK: - Habits

  @ViewBuilder
  private func habits(of profile: PlayerProfile, _ statistics: PlayerStatistics) -> some View {
    if let text = habitText(name: profile.name, statistics) {
      WizardNote(text: text, glyph: "bid")
    }
  }

  private func habitText(name: String, _ statistics: PlayerStatistics) -> String? {
    guard let tendency = statistics.tendency(), let averageMiss = statistics.averageMiss else { return nil }
    let direction: String
    switch tendency {
    case .overbids(let share):
      direction = AppText.format(
        "UI.Profile.Tendency.Over",
        fallback: "%1$@ tends to bet too high: %2$lld out of 10 missed bets.",
        name,
        Int((share * 10).rounded())
      )
    case .underbids(let share):
      direction = AppText.format(
        "UI.Profile.Tendency.Under",
        fallback: "%1$@ tends to bet too low: %2$lld out of 10 missed bets.",
        name,
        Int((share * 10).rounded())
      )
    case .balanced:
      direction = AppText.format(
        "UI.Profile.Tendency.Balanced",
        fallback: "%@ misses in both directions, too high as often as too low.",
        name
      )
    }
    // "Off by one" is what a miss usually is; only more than that says something.
    guard averageMiss >= 1.15 else { return direction }
    let miss = AppText.format(
      "UI.Profile.AverageMiss",
      fallback: "A miss is off by %@ tricks on average.",
      averageMiss.formatted(.number.precision(.fractionLength(1)).locale(locale))
    )
    return "\(direction) \(miss)"
  }

  // MARK: - Games and opponents

  @ViewBuilder
  private func recentGames(_ statistics: PlayerStatistics) -> some View {
    if !statistics.results.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle(
          "UI.Profile.RecentGames",
          detail: statistics.bestScore.map { AppText.format("UI.Profile.BestScore", fallback: "best score %lld", $0) }
        )
        ForEach(statistics.results.suffix(Self.recentGameCount).reversed()) { result in
          HStack(spacing: 12) {
            Text(verbatim: result.gameName)
              .foregroundStyle(WizardColor.text)
              .lineLimit(1)
            Spacer(minLength: 8)
            Text(
              verbatim: AppText.format(
                "UI.Profile.PlaceOf",
                fallback: "%1$lld of %2$lld",
                result.place,
                result.playerCount
              )
            )
            .foregroundStyle(result.place == 1 ? WizardColor.amber : WizardColor.muted)
            Text(verbatim: GameSessionScoreboardMetrics.scoreText(result.score))
              .font(WizardFont.section)
              .foregroundStyle(WizardColor.text)
              .frame(minWidth: 48, alignment: .trailing)
          }
          .font(.subheadline)
          .frame(minHeight: 32)
          .accessibilityElement(children: .combine)
        }
      }
    }
  }

  @ViewBuilder
  private func opponents(_ statistics: PlayerStatistics) -> some View {
    let known = statistics.opponents.compactMap { opponent in
      profiles[opponent.profileId].map { (profile: $0, record: opponent) }
    }
    if !known.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle("UI.Profile.Against")
        ForEach(known, id: \.profile.id) { opponent in
          HStack(spacing: 12) {
            PlayerAvatarView(appearance: opponent.profile.appearance, name: opponent.profile.name, size: 38)
            Text(verbatim: opponent.profile.name)
              .font(.headline)
              .foregroundStyle(WizardColor.text)
              .lineLimit(1)
            Spacer(minLength: 8)
            Text(
              verbatim: AppText.format(
                "UI.Profile.Against.Record",
                fallback: "%1$lld ahead, %2$lld behind",
                opponent.record.ahead,
                opponent.record.behind
              )
            )
            .font(.subheadline)
            .foregroundStyle(WizardColor.muted)
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
  }
}

/// Share of exact bets per hand size, one column each. The best one stands out.
private struct HandSizeChart: View {
  let statistics: PlayerStatistics

  @Environment(\.locale) private var locale

  private static let height: CGFloat = 84

  var body: some View {
    let columns = statistics.accuracyByHandSize
    let best = statistics.bestHandSize()
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle("UI.Profile.HandSizes.Title", detail: best.map(bestText))
      HStack(alignment: .bottom, spacing: columns.count > 12 ? 3 : 6) {
        ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
          VStack(spacing: 4) {
            CutTopShape(cut: 40, slope: 0.35)
              .fill(column.handSize == best?.handSize ? WizardColor.amber : WizardColor.accent)
              // Played only once: too little to compete with the best one.
              .opacity(best != nil && column.rounds < 2 ? 0.4 : 1)
              .frame(maxWidth: 32)
              // A hand size without a hit keeps a stub, so the column is still visible.
              .frame(height: max(4, Self.height * column.hitRate))
            // Narrow columns only label every other hand size.
            Text(verbatim: columns.count > 12 && index % 2 == 1 ? " " : "\(column.handSize)")
              .font(.caption2)
              .foregroundStyle(WizardColor.muted)
              .fixedSize()
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(verbatim: accessibilityText(column)))
        }
      }
      .frame(minHeight: Self.height, alignment: .bottom)
    }
    .wizardCard()
  }

  private func bestText(_ best: PlayerStatistics.HandSizeAccuracy) -> String {
    best.handSize == 1
      ? AppText.string("UI.Profile.HandSizes.Best.One", fallback: "best with 1 card")
      : AppText.format("UI.Profile.HandSizes.Best.Many", fallback: "best with %lld cards", best.handSize)
  }

  private func accessibilityText(_ column: PlayerStatistics.HandSizeAccuracy) -> String {
    AppText.format(
      "UI.Profile.HandSizes.Accessibility",
      fallback: "Hand size %1$lld: %2$@",
      column.handSize,
      StatisticsTexts.percent(column.hitRate)
    )
  }
}
