import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// The other players in the order they follow, with bet, tricks and how many cards they still have.
struct TableSeatsView: View {
  let snapshot: TableSnapshot
  /// Smaller and without the number of cards.
  var isCompact = false
  let onTap: (UUID) -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.locale) private var locale

  private var view: SeatView { snapshot.view }

  private var others: [Player] {
    let players = view.game.players
    guard let own = players.firstIndex(where: { $0.id == view.seat }) else { return players }
    return Array(players[(own + 1)...] + players[..<own])
  }

  var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) { seats }
    } else {
      HStack(alignment: .top, spacing: 6) { seats }
    }
  }

  private var seats: some View {
    ForEach(others, id: \.id) { player in
      Button {
        onTap(player.id)
      } label: {
        seat(player)
      }
      .buttonStyle(.plain)
    }
  }

  private func seat(_ player: Player) -> some View {
    let seat = view.seats[player.id]
    let isWaitedFor = view.stage.waitingFor.contains(player.id)
    return VStack(spacing: isCompact ? 1 : 4) {
      PlayerBadge(
        player: player,
        players: view.game.players,
        size: isCompact ? 28 : 38,
        isDealer: view.round?.dealer == player.id
      )
      .overlay(alignment: .topTrailing) { presenceMark(of: player) }
      Text(verbatim: player.name)
        .font(.caption.weight(.semibold))
        .foregroundStyle(WizardColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      TricksOfBetLabel(view: view, seat: player.id)
      if let open = seat?.openCards.first {
        CardFaceView(card: open, width: isCompact ? 32 : 40)
      } else if !isCompact, let count = seat?.cardCount, count > 0 {
        Label {
          Text(verbatim: "\(count)")
        } icon: {
          Image(systemName: "rectangle.portrait.on.rectangle.portrait.fill")
        }
        .font(.caption2)
        .foregroundStyle(WizardColor.muted)
        .accessibilityLabel(
          Text(verbatim: AppText.format("UI.CardTable.Cards.Accessibility", fallback: "%lld cards", count))
        )
      }
    }
    .padding(.vertical, isCompact ? 5 : 8)
    .padding(.horizontal, 2)
    .frame(maxWidth: .infinity)
    .background(
      isWaitedFor ? WizardColor.raised : WizardColor.card,
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
    .overlay {
      if isWaitedFor {
        RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(WizardColor.accent, lineWidth: 2)
      }
    }
    .animation(.snappy, value: isWaitedFor)
    .accessibilityElement(children: .combine)
    .accessibilityHint(Text("UI.GameSession.PlayerHistory.AccessibilityHint"))
  }

  @ViewBuilder
  private func presenceMark(of player: Player) -> some View {
    switch snapshot.presence[player.id] {
    case .away:
      Image(systemName: "iphone.slash")
        .font(.caption.weight(.bold))
        .foregroundStyle(WizardColor.ember)
        .offset(x: 10, y: -2)
        .accessibilityLabel(Text("UI.MultiplayerLobby.Seat.PhoneOffline"))
    case .computer where !player.isComputer:
      Image(systemName: "cpu.fill")
        .font(.caption.weight(.bold))
        .foregroundStyle(WizardColor.amber)
        .offset(x: 10, y: -2)
        .accessibilityLabel(Text("UI.CardTable.Seat.Computer"))
    case .computer, .present, nil:
      EmptyView()
    }
  }
}

/// "1 of 2": tricks won and the bet. A secret bet is only a seal.
struct TricksOfBetLabel: View {
  let view: SeatView
  let seat: UUID

  @Environment(\.locale) private var locale

  var body: some View {
    let won = view.seats[seat]?.wonTricks ?? 0
    let bet = view.round?.entries[seat]?.bet
    let hasBet = view.seats[seat]?.hasBet ?? false
    HStack(spacing: 2) {
      Text(verbatim: "\(won)/")
      if let bet {
        Text(verbatim: "\(bet)")
      } else if hasBet {
        Glyph("sealed", size: 16)
      } else {
        Text(verbatim: "–")
      }
    }
    .font(WizardFont.section)
    .foregroundStyle(color(won: won, bet: bet))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spoken(won: won, bet: bet, hasBet: hasBet)))
  }

  private func color(won: Int, bet: Int?) -> Color {
    guard let bet, won > 0 || view.lastTrick != nil else { return WizardColor.text }
    if won > bet { return WizardColor.ember }
    return won == bet ? WizardColor.accent : WizardColor.text
  }

  private func spoken(won: Int, bet: Int?, hasBet: Bool) -> String {
    if let bet {
      return AppText.format("UI.CardTable.Tricks.Accessibility", fallback: "Bet %1$lld, tricks %2$lld", bet, won)
    }
    return hasBet
      ? AppText.format("UI.CardTable.Tricks.Sealed.Accessibility", fallback: "Secret bet, tricks %lld", won)
      : AppText.string("UI.CardTable.Tricks.NoBet.Accessibility", fallback: "No bet yet")
  }
}
