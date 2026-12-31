import SwiftUI
import WizardCardPlay
import WizardDomain

/// What the finished round brought everyone, best first.
struct RoundResultView: View {
  let view: SeatView

  @Environment(\.locale) private var locale

  var body: some View {
    VStack(spacing: 10) {
      SectionTitle("UI.CardTable.RoundResult.Title")
      ForEach(view.game.standings) { standing in
        if let entry = view.round?.entries[standing.player.id] {
          row(standing, entry: entry)
        }
      }
    }
  }

  private func row(_ standing: Standing, entry: RoundEntry) -> some View {
    let points = (try? entry.pointsDelta()) ?? 0
    let name = TableTexts.label(of: standing.player, in: view)
    return HStack(spacing: 12) {
      PlayerBadge(
        player: standing.player,
        players: view.game.players,
        name: name,
        size: 40,
        isLeader: standing.place == 1
      )
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        Text(
          verbatim: AppText.format(
            "UI.CardTable.Tricks.Accessibility",
            fallback: "Bet %1$lld, tricks %2$lld",
            entry.bet ?? 0,
            entry.got ?? 0
          )
        )
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
      }
      Spacer(minLength: 8)
      Text(verbatim: GameSessionScoreboardMetrics.pointsText(points))
        .font(.subheadline.weight(.bold))
        .foregroundStyle(GameSessionScoreboardMetrics.pointsColor(points))
      Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
        .font(WizardFont.score)
        .foregroundStyle(WizardColor.text)
        .frame(minWidth: 46, alignment: .trailing)
    }
    .wizardCard(padding: 12, fill: standing.player.id == view.seat ? WizardColor.raised : WizardColor.card)
    .accessibilityElement(children: .combine)
  }
}
