import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// One player's game: place, score curve against the others and every round.
struct PlayerRoundHistorySheet: View {
  let game: Game
  let playerId: UUID
  /// Applies a correction of a finalized round (host / single-phone only). `nil`: read-only.
  var applyRoundEdit: (([GameCommand]) -> Error?)?

  private struct EditedRound: Identifiable {
    let id: Int
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var editedRound: EditedRound?

  private var canEdit: Bool {
    applyRoundEdit != nil && game.rounds.contains(where: \.isFinalized)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let standing = game.standings.first(where: { $0.player.id == playerId }) {
            summary(standing)
          }
          if game.rounds.filter(\.isFinalized).count > 1 {
            ScoreCurve(game: game, playerId: playerId)
          }
          if game.rounds.isEmpty {
            WizardEmptyState(
              illustration: "scene.emptyGames",
              title: "UI.GameSession.PlayerHistory.Empty.Title",
              message: "UI.GameSession.PlayerHistory.Empty.Description"
            )
          } else {
            rounds
            if canEdit {
              Text("UI.GameSession.PlayerHistory.EditRound.Hint")
                .font(.footnote)
                .foregroundStyle(WizardColor.muted)
            }
          }
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle(game.players.first { $0.id == playerId }?.name ?? "")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.Common.Done") { dismiss() }
        }
      }
      .sheet(item: $editedRound) { round in
        if let applyRoundEdit {
          RoundEditorView(game: game, roundIndex: round.id, onSave: applyRoundEdit)
        }
      }
    }
  }

  private func summary(_ standing: Standing) -> some View {
    HStack(spacing: 14) {
      PlayerBadge(player: standing.player, players: game.players, size: 58)
      fact(
        GameSessionScoreboardMetrics.placeText(standing.place),
        titleKey: "UI.GameSession.PlayerHistory.Banner.RankCaption"
      )
      fact(GameSessionScoreboardMetrics.scoreText(standing.score), titleKey: "UI.GameSession.PlayerHistory.Banner.TotalCaption")
    }
    .wizardCard(padding: 14)
  }

  private func fact(_ value: String, titleKey: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: value)
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
      Text(titleKey)
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  // MARK: - Rounds

  private var rounds: some View {
    Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 0) {
      GridRow {
        columnTitle("UI.GameSession.PlayerHistory.Column.Round")
          .gridColumnAlignment(.leading)
        columnTitle("UI.GameSession.Entry.Bet")
        columnTitle("UI.GameSession.Entry.Won")
        columnTitle("UI.GameSession.PlayerHistory.Column.Points")
        columnTitle("UI.GameSession.PlayerHistory.Column.CumulativeTotal")
        if canEdit {
          columnTitle("UI.Common.Edit").hidden()
        }
      }
      .padding(.bottom, 8)

      ForEach(Array(game.rounds.enumerated()), id: \.offset) { index, round in
        Rectangle()
          .fill(WizardColor.line)
          .frame(height: 1)
        row(index: index, round: round)
      }
    }
    .wizardCard(padding: 14)
  }

  private func columnTitle(_ key: LocalizedStringKey) -> some View {
    Text(key)
      .font(.caption)
      .foregroundStyle(WizardColor.muted)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
  }

  private func row(index: Int, round: Round) -> some View {
    let entry = round.entries[playerId]
    let isRevealed = game.areBetsRevealed(inRoundAt: index)
    let points = round.isFinalized ? entry.flatMap { try? $0.pointsDelta() } : nil
    return GridRow {
      Text(verbatim: "\(index + 1)")
        .foregroundStyle(WizardColor.muted)
      Text(verbatim: isRevealed ? entry?.bet.map(String.init) ?? "–" : "•")
      Text(verbatim: entry?.got.map(String.init) ?? "–")
      Text(verbatim: points.map(GameSessionScoreboardMetrics.pointsText) ?? "–")
        .foregroundStyle(points.map(GameSessionScoreboardMetrics.pointsColor) ?? WizardColor.muted)
      Text(
        verbatim: round.isFinalized
          ? GameSessionScoreboardMetrics.scoreText(game.score(of: playerId, throughRoundAt: index))
          : "–"
      )
      if canEdit {
        editButton(index: index, round: round)
      }
    }
    .font(WizardFont.section)
    .foregroundStyle(WizardColor.text)
    .frame(minHeight: 44)
  }

  private func editButton(index: Int, round: Round) -> some View {
    Button {
      editedRound = EditedRound(id: index)
    } label: {
      Image(systemName: "pencil")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WizardColor.accent)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .opacity(round.isFinalized ? 1 : 0)
    .disabled(!round.isFinalized)
    .accessibilityHidden(!round.isFinalized)
    .accessibilityLabel(
      Text(verbatim: AppText.format("UI.RoundEditor.Open", fallback: "Edit round %lld", index + 1))
    )
    .accessibilityHint(Text("UI.GameSession.PlayerHistory.EditRound.AccessibilityHint"))
  }
}

/// Running scores of all players; one of them in front.
private struct ScoreCurve: View {
  let game: Game
  let playerId: UUID

  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles

  var body: some View {
    let curves = game.players.map { player in
      (
        player: player,
        points: [0] + game.rounds.indices
          .filter { game.rounds[$0].isFinalized }
          .map { game.score(of: player.id, throughRoundAt: $0) }
      )
    }
    let values = curves.flatMap(\.points)
    let lowest = values.min() ?? 0
    let highest = max(values.max() ?? 0, lowest + 1)

    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.GameSession.PlayerHistory.Curve.Title")
      ZStack {
        // The line of the shown player is drawn last, above the others.
        ForEach(curves.sorted { a, _ in a.player.id != playerId }, id: \.player.id) { curve in
          let isShown = curve.player.id == playerId
          CurveShape(points: curve.points, range: lowest...highest)
            .stroke(
              isShown
                ? WizardColor.player(profiles.appearance(of: curve.player, among: game.players).color)
                : WizardColor.line,
              style: StrokeStyle(lineWidth: isShown ? 3 : 1.5, lineCap: .round, lineJoin: .round)
            )
        }
      }
      .frame(height: 110)
      .padding(.vertical, 4)
    }
    .wizardCard(padding: 14)
    // The table below has the same numbers.
    .accessibilityHidden(true)
  }
}

private struct CurveShape: Shape {
  let points: [Int]
  let range: ClosedRange<Int>

  func path(in rect: CGRect) -> Path {
    guard points.count > 1 else { return Path() }
    let step = rect.width / CGFloat(points.count - 1)
    let span = CGFloat(range.upperBound - range.lowerBound)
    var path = Path()
    path.addLines(
      points.enumerated().map { index, value in
        CGPoint(
          x: rect.minX + CGFloat(index) * step,
          y: rect.maxY - CGFloat(value - range.lowerBound) / span * rect.height
        )
      }
    )
    return path
  }
}

extension Game {
  /// Points after the given round (finalized rounds only).
  func score(of playerId: UUID, throughRoundAt index: Int) -> Int {
    rounds.prefix(index + 1).reduce(0) { total, round in
      guard round.isFinalized, let points = try? round.entries[playerId]?.pointsDelta() else { return total }
      return total + points
    }
  }
}
