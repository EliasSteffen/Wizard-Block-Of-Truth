import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// The end of a game: winner, podium and the moments worth remembering.
struct GameOverView: View {
  let game: Game
  /// Other games of these players, for what the orb thought at half-time.
  var history: [Game] = []
  var onPlayerTap: ((UUID) -> Void)?

  @Environment(\.locale) private var locale

  var body: some View {
    let standings = game.standings

    VStack(spacing: 18) {
      VStack(spacing: 4) {
        Illustration(name: "scene.victory", width: 260, height: 167)
        Text(verbatim: headline)
          .font(WizardFont.hero)
          .foregroundStyle(WizardColor.text)
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
      }

      podium(standings)

      if standings.count > 3 {
        VStack(spacing: 8) {
          ForEach(standings.dropFirst(3)) { standing in
            Button {
              onPlayerTap?(standing.player.id)
            } label: {
              HStack(spacing: 12) {
                Text(verbatim: GameSessionScoreboardMetrics.placeText(standing.place))
                  .font(.footnote)
                  .foregroundStyle(WizardColor.muted)
                PlayerBadge(player: standing.player, players: game.players, size: 36)
                Text(verbatim: standing.player.name)
                  .font(.headline)
                  .foregroundStyle(WizardColor.text)
                Spacer(minLength: 8)
                Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
                  .font(WizardFont.score)
                  .foregroundStyle(WizardColor.text)
              }
              .wizardCard(padding: 12)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
          }
        }
      }

      if let highlights = game.highlights {
        highlightRows(highlights)
      }

      if let favorite = GameForecast.halftimeFavorite(of: game, history: history) {
        OrbLine(text: OrbTexts.review(favorite: favorite, winners: game.winners))
      }
    }
  }

  private var headline: String {
    let winners = game.winners.map(\.name)
    if winners.count == 1 {
      return AppText.format("UI.GameOver.Winner.One", fallback: "%@ wins", winners[0])
    }
    return AppText.format("UI.GameOver.Winner.Many", fallback: "%@ win together", AppText.list(winners))
  }

  // MARK: - Podium

  /// Second, first, third from left to right.
  private func podium(_ standings: [Standing]) -> some View {
    let order = [1, 0, 2].filter { standings.indices.contains($0) }
    return HStack(alignment: .bottom, spacing: 8) {
      ForEach(order, id: \.self) { index in
        step(standings[index], position: index)
      }
    }
    .frame(maxWidth: 420)
  }

  private func step(_ standing: Standing, position: Int) -> some View {
    let isWinner = standing.place == 1
    let height: CGFloat = [132, 94, 74][position]
    return Button {
      onPlayerTap?(standing.player.id)
    } label: {
      VStack(spacing: 8) {
        PlayerBadge(player: standing.player, players: game.players, size: isWinner ? 62 : 50)
        Text(verbatim: standing.player.name)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        VStack(spacing: 4) {
          Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
            .font(isWinner ? WizardFont.hero : WizardFont.title)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
          Text(verbatim: GameSessionScoreboardMetrics.placeText(standing.place))
            .font(.footnote)
        }
        .foregroundStyle(isWinner ? WizardColor.onAccent : WizardColor.text)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(isWinner ? WizardColor.amber : WizardColor.raised, in: CutTopShape(cut: 12))
      }
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }

  // MARK: - Highlights

  @ViewBuilder
  private func highlightRows(_ highlights: GameHighlights) -> some View {
    VStack(spacing: 14) {
      if let sharpest = highlights.sharpestBets {
        highlight(
          glyph: "target",
          title: "UI.GameOver.SharpestBets",
          detail: AppText.format(
            "UI.GameOver.SharpestBets.Detail",
            fallback: "%1$lld of %2$lld rounds exactly right",
            sharpest.hits,
            sharpest.rounds
          ),
          player: sharpest.player
        )
      }
      if let biggest = highlights.biggestRound {
        highlight(
          glyph: "flame",
          title: "UI.GameOver.BiggestRound",
          detail: AppText.format(
            "UI.GameOver.BiggestRound.Detail",
            fallback: "+%1$lld in round %2$lld",
            biggest.points,
            biggest.roundIndex + 1
          ),
          player: biggest.player
        )
      }
    }
  }

  private func highlight(glyph: String, title: LocalizedStringKey, detail: String, player: Player) -> some View {
    HStack(spacing: 14) {
      Glyph(glyph, size: 28)
        .foregroundStyle(WizardColor.accent)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
        Text(verbatim: detail)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      Spacer(minLength: 8)
      PlayerBadge(player: player, players: game.players, size: 36)
        .accessibilityHidden(false)
        .accessibilityLabel(Text(verbatim: player.name))
    }
    .accessibilityElement(children: .combine)
  }
}
