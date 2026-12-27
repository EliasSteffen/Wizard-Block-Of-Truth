import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Hidden and secret bets on one phone: it goes around, and only the person holding it sees their number.
struct SealedBetsView: View {
  let game: Game
  /// Who bets on this phone, in betting order.
  let playerIDs: [UUID]
  let onSave: ([GameCommand]) -> Error?

  private enum Step: Equatable {
    case handOver
    case choose
  }

  @State private var position = 0
  @State private var step = Step.handOver
  @State private var choice: Int?
  @State private var errorText: String?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  private var round: Round? { game.currentRound }

  private var player: Player? {
    guard playerIDs.indices.contains(position) else { return nil }
    return game.players.first { $0.id == playerIDs[position] }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 22) {
          if let player, let round {
            switch step {
            case .handOver:
              handOver(to: player, round: round)
            case .choose:
              choose(player, round: round)
            }
          }
          if let errorText {
            WizardNote(text: errorText, tint: WizardColor.ember)
          }
        }
        .padding(20)
      }
      .scrollBounceBehavior(.basedOnSize)
      .wizardBackground()
      .navigationTitle(
        AppText.format("UI.ValueEntry.Title.Bets", fallback: "Round %lld: bets", game.currentRoundIndex + 1)
      )
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) { action }
    }
    .interactiveDismissDisabled()
    .animation(.snappy, value: step)
  }

  private func handOver(to player: Player, round: Round) -> some View {
    VStack(spacing: 22) {
      Illustration(name: "scene.sealed", width: 280, height: 180)
      HStack(spacing: 14) {
        PlayerBadge(player: player, players: game.players, size: 54)
        Text(verbatim: AppText.format("UI.SealedBets.HandOver", fallback: "Pass the phone to %@", player.name))
          .font(WizardFont.title)
          .foregroundStyle(WizardColor.text)
          .accessibilityAddTraits(.isHeader)
      }
      Text(game.rules.bidding == .secret ? "UI.SealedBets.Explanation.Secret" : "UI.SealedBets.Explanation.Hidden")
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .multilineTextAlignment(.center)
      sealedStrip(round: round)
    }
  }

  private func sealedStrip(round: Round) -> some View {
    HStack(spacing: 8) {
      ForEach(game.playersInBettingOrder(for: round), id: \.id) { other in
        let isSealed = round.entries[other.id]?.bet != nil
        VStack(spacing: 8) {
          PlayerBadge(player: other, players: game.players, size: 38, isDealer: round.dealer == other.id)
          Glyph(isSealed ? "sealed" : "bid", size: 22)
            .foregroundStyle(isSealed ? WizardColor.amber : WizardColor.line)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: other.name))
        .accessibilityValue(
          isSealed
            ? Text("UI.GameSession.Entry.Sealed")
            : Text(verbatim: AppText.string("UI.Common.EmptyValue", fallback: "—"))
        )
      }
    }
  }

  private func choose(_ player: Player, round: Round) -> some View {
    VStack(spacing: 20) {
      PlayerBadge(player: player, players: game.players, size: 64, isDealer: round.dealer == player.id)
      Text(verbatim: AppText.format("UI.ValueEntry.Question.Bets", fallback: "%@, how many tricks?", player.name))
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
        .multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)
      NumberGrid(maximum: round.handSize, selected: choice) { choice = $0 }
    }
  }

  private var action: some View {
    Group {
      switch step {
      case .handOver:
        Button {
          choice = nil
          step = .choose
        } label: {
          Text(verbatim: AppText.format("UI.SealedBets.Ready", fallback: "I’m %@", player?.name ?? ""))
        }
      case .choose:
        Button(action: seal) {
          Label { Text("UI.SealedBets.Seal") } icon: { Glyph("seal") }
        }
        .disabled(choice == nil)
      }
    }
    .buttonStyle(.wizardPrimary)
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .background(WizardColor.background)
  }

  /// Each bet is saved right away, so closing the screen never loses the ones already sealed.
  private func seal() {
    guard let player, let choice else { return }
    if let error = onSave([.submitBet(playerId: player.id, roundIndex: game.currentRoundIndex, bet: choice)]) {
      errorText = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
      return
    }
    errorText = nil
    self.choice = nil
    if position + 1 < playerIDs.count {
      position += 1
      step = .handOver
    } else {
      dismiss()
    }
  }
}
