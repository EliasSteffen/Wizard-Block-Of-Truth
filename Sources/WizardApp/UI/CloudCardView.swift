import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// The Cloud was played: whoever took that trick changes their bet by one.
struct CloudCardView: View {
  let game: Game
  let onSave: ([GameCommand]) -> Error?

  private struct Change: Equatable {
    var playerId: UUID
    var delta: Int
  }

  @State private var change: Change?
  @State private var errorText: String?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      ScrollView {
        if let round = game.currentRound {
          VStack(spacing: 18) {
            HStack(spacing: 16) {
              Illustration(name: "card.cloud", width: 104, height: 104)
              VStack(alignment: .leading, spacing: 8) {
                Text("UI.CloudCard.Question")
                  .font(WizardFont.section)
                  .foregroundStyle(WizardColor.text)
                  .accessibilityAddTraits(.isHeader)
                Text("UI.CloudCard.Explanation")
                  .font(.subheadline)
                  .foregroundStyle(WizardColor.muted)
              }
              .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
            }
            VStack(spacing: 8) {
              ForEach(game.playersInBettingOrder(for: round), id: \.id) { player in
                row(player, round: round)
              }
            }
            Text("UI.CloudCard.BombNote")
              .font(.footnote)
              .foregroundStyle(WizardColor.muted)
              .frame(maxWidth: .infinity, alignment: .leading)
            if let errorText {
              WizardNote(text: errorText, tint: WizardColor.ember)
            }
          }
          .padding(20)
        }
      }
      .wizardBackground()
      .navigationTitle("UI.CloudCard.Title")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(action: save) {
          Label { Text(verbatim: saveTitle) } icon: { Glyph("cloud") }
        }
        .buttonStyle(.wizardPrimary)
        .disabled(change == nil)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(WizardColor.background)
      }
    }
  }

  /// A secret bet stays secret: only the change is shown.
  private var showsBets: Bool {
    game.areBetsRevealed(inRoundAt: game.currentRoundIndex)
  }

  private func row(_ player: Player, round: Round) -> some View {
    let bet = round.entries[player.id]?.bet ?? 0
    let isChanged = change?.playerId == player.id
    return HStack(spacing: 12) {
      PlayerBadge(player: player, players: game.players, size: 42)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: player.name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
        if showsBets {
          Text(
            verbatim: isChanged
              ? AppText.format(
                "UI.CloudCard.Bet.Changed", fallback: "Bet %1$lld, now %2$lld", bet, bet + (change?.delta ?? 0)
              )
              : AppText.format("UI.CloudCard.Bet", fallback: "Bet %lld", bet)
          )
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
        }
      }
      Spacer(minLength: 0)
      ForEach([-1, 1], id: \.self) { delta in
        deltaButton(player, delta: delta, bet: bet, round: round)
      }
    }
    .wizardCard(padding: 12, fill: isChanged ? WizardColor.raised : WizardColor.card)
  }

  private func deltaButton(_ player: Player, delta: Int, bet: Int, round: Round) -> some View {
    let isSelected = change == Change(playerId: player.id, delta: delta)
    let bets = round.entries.mapValues { $0.bet ?? 0 }
    let allowed = CloudCardAdjustmentRules.allowedRange(
      playerId: player.id,
      handSize: round.handSize,
      playerIds: game.players.map(\.id),
      baseBets: bets,
      editedBets: bets
    )
    return Button {
      change = isSelected ? nil : Change(playerId: player.id, delta: delta)
    } label: {
      Text(verbatim: GameSessionScoreboardMetrics.pointsText(delta))
        .font(WizardFont.section)
        .foregroundStyle(isSelected ? WizardColor.onAccent : WizardColor.text)
        .frame(width: 52, height: 50)
        .background(isSelected ? WizardColor.magenta : WizardColor.background, in: HexagonShape())
        .contentShape(HexagonShape())
    }
    .buttonStyle(.plain)
    .disabled(!allowed.contains(bet + delta))
    .opacity(allowed.contains(bet + delta) ? 1 : 0.35)
    .accessibilityLabel(
      Text(verbatim: "\(player.name), \(GameSessionScoreboardMetrics.pointsText(delta))")
    )
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var saveTitle: String {
    guard let change,
          let player = game.players.first(where: { $0.id == change.playerId }),
          let bet = game.currentRound?.entries[change.playerId]?.bet
    else { return AppText.string("UI.CloudCard.Save", fallback: "Change the bet") }
    guard showsBets else {
      return AppText.format(
        "UI.CloudCard.Save.Secret",
        fallback: "%1$@: %2$@",
        player.name,
        GameSessionScoreboardMetrics.pointsText(change.delta)
      )
    }
    return AppText.format("UI.CloudCard.Save.Player", fallback: "%1$@ now needs %2$lld", player.name, bet + change.delta)
  }

  private func save() {
    let roundIndex = game.currentRoundIndex
    guard let change, let bet = game.currentRound?.entries[change.playerId]?.bet else { return }
    let error = onSave([
      .submitBet(playerId: change.playerId, roundIndex: roundIndex, bet: bet + change.delta),
      .markCloudCardResolved(roundIndex: roundIndex),
    ])
    if let error {
      errorText = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    } else {
      dismiss()
    }
  }
}
