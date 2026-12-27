import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Texts of the crystal ball: a joke with real numbers behind it (`GameForecast`).
enum OrbTexts {
  /// The one quiet line under the scoreboard. The wording changes from round to round.
  static func line(for forecast: GameForecast, roundIndex: Int) -> String {
    guard let favorite = forecast.favorite else {
      return AppText.string("UI.Orb.Line.Fog", fallback: "The orb sees only fog. Nobody stands out yet.")
    }
    let name = favorite.player.name
    let score = favorite.finalScore
    switch roundIndex % 3 {
    case 0:
      return AppText.format("UI.Orb.Line.1", fallback: "The orb sees %1$@ winning with about %2$lld.", name, score)
    case 1:
      return AppText.format("UI.Orb.Line.2", fallback: "The orb mumbles “%1$@” and something like %2$lld.", name, score)
    default:
      return AppText.format("UI.Orb.Line.3", fallback: "If the orb is right, %1$@ ends up on top with %2$lld.", name, score)
    }
  }

  static func bet(of forecast: GameForecast.PlayerForecast) -> String {
    let bet = forecast.bet
    switch (forecast.isBetPlaced, forecast.outcome) {
    case (false, .exact):
      return AppText.format("UI.Orb.Likely.Exact", fallback: "Probably bets %lld and gets it right", bet)
    case (false, .tooMany(let by)):
      return AppText.format("UI.Orb.Likely.TooMany", fallback: "Probably bets %1$lld and takes %2$lld too many", bet, by)
    case (false, .tooFew(let by)):
      return AppText.format("UI.Orb.Likely.TooFew", fallback: "Probably bets %1$lld and ends up %2$lld short", bet, by)
    case (true, .exact):
      return AppText.format("UI.Orb.Placed.Exact", fallback: "Bet %lld, probably right", bet)
    case (true, .tooMany(let by)):
      return AppText.format("UI.Orb.Placed.TooMany", fallback: "Bet %1$lld, probably takes %2$lld too many", bet, by)
    case (true, .tooFew(let by)):
      return AppText.format("UI.Orb.Placed.TooFew", fallback: "Bet %1$lld, probably ends up %2$lld short", bet, by)
    }
  }

  /// Under the final score: was the orb right halfway through?
  static func review(favorite: Player, winners: [Player]) -> String {
    winners.contains { $0.id == favorite.id }
      ? AppText.format("UI.Orb.Review.Right", fallback: "The orb had seen %@ winning at half-time.", favorite.name)
      : AppText.format("UI.Orb.Review.Wrong", fallback: "At half-time the orb was sure it would be %@.", favorite.name)
  }
}

/// Small print below the scoreboard; tap for the details.
struct OrbLine: View {
  let text: String
  var action: (() -> Void)?

  var body: some View {
    Button {
      action?()
    } label: {
      HStack(spacing: 6) {
        Image("avatar.orb")
          .renderingMode(.template)
          .resizable()
          .scaledToFit()
          .frame(width: 14, height: 14)
          .accessibilityHidden(true)
        Text(verbatim: text)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
      }
      .font(.caption)
      .foregroundStyle(WizardColor.muted.opacity(0.85))
      .padding(.vertical, 8)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .allowsHitTesting(action != nil)
    .accessibilityRemoveTraits(action == nil ? .isButton : [])
    .accessibilityHint(action == nil ? Text(verbatim: "") : Text("UI.Orb.Line.AccessibilityHint"))
  }
}

/// Everything the orb claims to know about the open round and the end of the game.
struct OrbForecastSheet: View {
  let game: Game
  let forecast: GameForecast

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(forecast.players) { player in
            HStack(spacing: 12) {
              PlayerBadge(player: player.player, players: game.players, size: 38)
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: player.player.name)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(WizardColor.text)
                Text(verbatim: OrbTexts.bet(of: player))
                  .font(.footnote)
                  .foregroundStyle(WizardColor.muted)
                  .fixedSize(horizontal: false, vertical: true)
              }
              Spacer(minLength: 8)
              VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: "≈ \(GameSessionScoreboardMetrics.scoreText(player.finalScore))")
                  .font(WizardFont.section)
                  .foregroundStyle(WizardColor.text)
                Text("UI.Orb.Sheet.FinalScore")
                  .font(.caption2)
                  .foregroundStyle(WizardColor.muted)
              }
            }
            .accessibilityElement(children: .combine)
          }
          Text("UI.Orb.Sheet.Footer")
            .font(.caption)
            .foregroundStyle(WizardColor.muted)
            .padding(.top, 6)
        }
        .padding(20)
      }
      .wizardBackground()
      .navigationTitle("UI.Orb.Sheet.Title")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("UI.Common.Done") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }
}
