import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// The whole block on one page: every round with bet, won tricks and running score of every player.
struct ScoreSheetView: View {
  let game: Game
  /// Applies a correction of a finalized round (host / single-phone only). `nil`: read-only.
  var applyRoundEdit: (([GameCommand]) -> Error?)?

  private struct EditedRound: Identifiable {
    let id: Int
  }

  @State private var editedRound: EditedRound?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 78
  @ScaledMetric(relativeTo: .body) private var roundColumnWidth: CGFloat = 40

  var body: some View {
    NavigationStack {
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 12) {
          ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
              header
              ForEach(Array(game.rounds.enumerated()), id: \.offset) { index, round in
                Rectangle()
                  .fill(WizardColor.line)
                  .frame(height: 1)
                row(index: index, round: round)
              }
            }
          }
          .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
          .scrollIndicators(.hidden)
          .wizardCard(padding: 12)

          Text(applyRoundEdit == nil ? "UI.ScoreSheet.Legend" : "UI.ScoreSheet.Legend.Editable")
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
        }
        .padding(16)
      }
      .wizardBackground()
      .navigationTitle("UI.ScoreSheet.Title")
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

  private var header: some View {
    HStack(spacing: 0) {
      Color.clear
        .frame(width: roundColumnWidth, height: 1)
      ForEach(game.players, id: \.id) { player in
        VStack(spacing: 4) {
          PlayerBadge(player: player, players: game.players, size: 30)
          Text(verbatim: player.name)
            .font(.caption.weight(.semibold))
            .foregroundStyle(WizardColor.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(width: columnWidth)
      }
    }
    .padding(.bottom, 8)
  }

  @ViewBuilder
  private func row(index: Int, round: Round) -> some View {
    let content = HStack(spacing: 0) {
      HStack(spacing: 4) {
        Text(verbatim: "\(index + 1)")
          .font(WizardFont.section)
          .foregroundStyle(WizardColor.muted)
        if let trump = round.trump {
          TrumpMark(trump: trump, size: 11)
        }
      }
      .frame(width: roundColumnWidth, alignment: .leading)
      ForEach(game.players, id: \.id) { player in
        cell(player: player, index: index, round: round)
          .frame(width: columnWidth)
      }
    }
    .padding(.vertical, 8)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)

    if applyRoundEdit != nil, round.isFinalized {
      Button {
        editedRound = EditedRound(id: index)
      } label: {
        content
      }
      .buttonStyle(.plain)
      .accessibilityHint(Text("UI.GameSession.PlayerHistory.EditRound.AccessibilityHint"))
    } else {
      content
    }
  }

  private func cell(player: Player, index: Int, round: Round) -> some View {
    let entry = round.entries[player.id]
    let isHit = entry?.bet != nil && entry?.bet == entry?.got
    let bet = game.areBetsRevealed(inRoundAt: index) ? entry?.bet.map(String.init) ?? "–" : "•"
    return VStack(spacing: 1) {
      Text(
        verbatim: round.isFinalized
          ? GameSessionScoreboardMetrics.scoreText(game.score(of: player.id, throughRoundAt: index))
          : "–"
      )
        .font(WizardFont.section)
        .foregroundStyle(WizardColor.text)
      Text(verbatim: "\(bet) / \(entry?.got.map(String.init) ?? "–")")
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(round.isFinalized ? (isHit ? WizardColor.accent : WizardColor.ember) : WizardColor.muted)
    }
  }
}
