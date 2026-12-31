import SwiftUI
import WizardCardPlay
import WizardDomain

/// What the finished round brought everyone, best first. Lies over the table for a moment, a tap closes it earlier.
struct RoundResultView: View {
  let view: SeatView
  let onClose: () -> Void

  @Environment(\.accessibilityVoiceOverEnabled) private var isReadOut
  @Environment(\.locale) private var locale

  var body: some View {
    ZStack {
      WizardColor.background.opacity(0.25)
        .ignoresSafeArea()
      ViewThatFits(in: .vertical) {
        rows
        ScrollView { rows }
      }
      .background(WizardColor.card.opacity(0.82), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .strokeBorder(WizardColor.line, lineWidth: 1)
      }
      .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
      .frame(maxWidth: 360)
      .padding(20)
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: onClose)
    .accessibilityAddTraits(.isModal)
    .accessibilityAction(.escape, onClose)
    .task {
      guard (try? await Task.sleep(for: .seconds(isReadOut ? 9 : 5))) != nil else { return }
      onClose()
    }
  }

  private var rows: some View {
    VStack(spacing: 12) {
      SectionTitle("UI.CardTable.RoundResult.Title")
      ForEach(view.game.standings) { standing in
        if let entry = view.round?.entries[standing.player.id] {
          row(standing, points: (try? entry.pointsDelta()) ?? 0)
        }
      }
      // In the last trick there is no other time to say it, and it decides about the points.
      if let note = TableTexts.cloudNote(for: view) {
        Text(verbatim: note)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(20)
  }

  private func row(_ standing: Standing, points: Int) -> some View {
    let isOwn = standing.player.id == view.seat
    let name = TableTexts.label(of: standing.player, in: view)
    return HStack(spacing: 12) {
      PlayerBadge(
        player: standing.player,
        players: view.game.players,
        name: name,
        size: 34,
        isLeader: standing.place == 1
      )
      Text(verbatim: name)
        .font(isOwn ? .headline.weight(.bold) : .headline)
        .foregroundStyle(isOwn ? WizardColor.accent : WizardColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Spacer(minLength: 8)
      Text(verbatim: GameSessionScoreboardMetrics.pointsText(points))
        .font(.headline.weight(.bold))
        .foregroundStyle(GameSessionScoreboardMetrics.pointsColor(points))
      Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
        .font(WizardFont.score)
        .foregroundStyle(WizardColor.text)
        .frame(minWidth: 54, alignment: .trailing)
    }
    .accessibilityElement(children: .combine)
  }
}
