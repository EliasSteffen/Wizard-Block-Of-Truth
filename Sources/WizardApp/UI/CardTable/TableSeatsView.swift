import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Everything on the table is measured in this coordinate space, so that cards know the way to a player.
enum TableSpace {
  static let name = "cardTable"
}

extension View {
  /// Reports where the middle of this view is on the table.
  func onTableCenterChange(_ action: @escaping (CGPoint) -> Void) -> some View {
    onGeometryChange(for: CGPoint.self) { proxy in
      let frame = proxy.frame(in: .named(TableSpace.name))
      return CGPoint(x: frame.midX, y: frame.midY)
    } action: {
      action($0)
    }
  }
}

/// The other players in the order they follow, with what they bet.
struct TableSeatsView: View {
  static let spacing: CGFloat = 6

  let snapshot: TableSnapshot
  let players: [Player]
  /// Tricks won in this round; `nil` as long as nobody has any.
  let wonTricks: [UUID: Int]?
  /// Whose turn it is, once this screen has shown everything before.
  let waitingFor: [UUID]
  var isCompact = false
  /// Middle of each player's avatar.
  @Binding var centers: [UUID: CGPoint]
  let onTap: (UUID) -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.locale) private var locale

  private var view: SeatView { snapshot.view }

  var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) { seats }
    } else {
      HStack(alignment: .top, spacing: Self.spacing) { seats }
    }
  }

  private var seats: some View {
    ForEach(players, id: \.id) { player in
      Button {
        onTap(player.id)
      } label: {
        seat(player)
      }
      .buttonStyle(.plain)
    }
  }

  private func seat(_ player: Player) -> some View {
    let isWaitedFor = waitingFor.contains(player.id)
    return VStack(spacing: isCompact ? 1 : 4) {
      PlayerBadge(
        player: player,
        players: view.game.players,
        size: isCompact ? 28 : 38,
        isDealer: view.round?.dealer == player.id
      )
      .overlay(alignment: .topTrailing) { presenceMark(of: player) }
      .onTableCenterChange { centers[player.id] = $0 }
      Text(verbatim: player.name)
        .font(.caption.weight(.semibold))
        .foregroundStyle(WizardColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      BetLabel(view: view, seat: player.id)
      if let won = wonTricks?[player.id] {
        WonTricksLabel(won: won, bet: view.round?.entries[player.id]?.bet)
      }
      if let open = view.seats[player.id]?.openCards.first {
        CardFaceView(card: open, width: isCompact ? 32 : 44)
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

/// "Bet 1". Empty before the bet; a secret one is only a seal.
struct BetLabel: View {
  let view: SeatView
  let seat: UUID

  @Environment(\.locale) private var locale

  var body: some View {
    let bet = view.round?.entries[seat]?.bet
    let hasBet = view.seats[seat]?.hasBet ?? false
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text("UI.GameSession.Entry.Bet")
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
      if let bet {
        Text(verbatim: "\(bet)")
          .font(WizardFont.section)
          .foregroundStyle(WizardColor.text)
      } else {
        // Keeps the height of the line.
        Text(verbatim: "0")
          .font(WizardFont.section)
          .hidden()
          .overlay { Glyph("sealed", size: 16).foregroundStyle(WizardColor.text) }
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .opacity(hasBet ? 1 : 0)
    .animation(.snappy, value: hasBet)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spoken(bet: bet, hasBet: hasBet)))
  }

  private func spoken(bet: Int?, hasBet: Bool) -> String {
    if let bet {
      return AppText.format("UI.CardTable.Bet.Accessibility", fallback: "Bet %lld", bet)
    }
    return hasBet
      ? AppText.string("UI.CardTable.Bet.Sealed.Accessibility", fallback: "Secret bet")
      : AppText.string("UI.CardTable.Tricks.NoBet.Accessibility", fallback: "No bet yet")
  }
}

/// "Won 1", colored once the bet is hit or missed.
private struct WonTricksLabel: View {
  let won: Int
  let bet: Int?

  var body: some View {
    HStack(spacing: 4) {
      Text("UI.GameSession.Entry.Won")
      Text(verbatim: "\(won)")
        .fontWeight(.bold)
        .contentTransition(.numericText(value: Double(won)))
    }
    .font(.caption)
    .foregroundStyle(color)
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .animation(.snappy, value: won)
    .accessibilityElement(children: .combine)
  }

  private var color: Color {
    guard let bet, won >= bet else { return WizardColor.muted }
    return won == bet ? WizardColor.accent : WizardColor.ember
  }
}
