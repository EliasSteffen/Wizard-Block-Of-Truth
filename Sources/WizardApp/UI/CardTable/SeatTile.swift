import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Someone at the table: picture, name, bet and the tricks won so far as a small pile. Glows when it is their turn.
struct SeatTile: View {
  let player: Player
  let view: SeatView
  let presence: SeatPresence?
  let wonTricks: Int
  let isTurn: Bool
  let isCompact: Bool

  @Environment(\.locale) private var locale

  private var name: String { TableTexts.label(of: player, in: view) }
  private var bet: Int? { view.round?.entries[player.id]?.bet }

  var body: some View {
    VStack(spacing: 0) {
      PlayerBadge(
        player: player,
        players: view.game.players,
        name: name,
        size: isCompact ? 28 : 36,
        isDealer: view.round?.dealer == player.id
      )
      .overlay(alignment: .topTrailing) { presenceMark }
      .background {
        if isTurn {
          HexagonShape()
            .fill(WizardColor.accent)
            .padding(-3)
            .shadow(color: WizardColor.accent, radius: 8)
        }
      }
      .scaleEffect(isTurn && !isCompact ? 1.1 : 1)
      Text(verbatim: name)
        .font(.caption.weight(.semibold))
        .foregroundStyle(isTurn ? WizardColor.accent : WizardColor.text)
        .padding(.top, isCompact ? 1 : 2)
      if view.seats[player.id]?.hasBet == true {
        betLabel
      }
      Spacer(minLength: 0)
      WonTricksPile(count: wonTricks)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
    .animation(.snappy, value: isTurn)
    .animation(.snappy, value: bet)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spoken))
    .accessibilityHint(Text("UI.GameSession.PlayerHistory.AccessibilityHint"))
    .accessibilityAddTraits(isTurn ? .isSelected : [])
  }

  /// "Bet 1". A secret bet is only a seal.
  private var betLabel: some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text("UI.GameSession.Entry.Bet")
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
      if let bet {
        Text(verbatim: "\(bet)")
          .font(WizardFont.display(isCompact ? 17 : 20))
          .foregroundStyle(WizardColor.text)
      } else {
        Glyph("sealed", size: 15)
          .foregroundStyle(WizardColor.text)
      }
    }
    .frame(height: isCompact ? 17 : 21)
  }

  @ViewBuilder
  private var presenceMark: some View {
    switch presence {
    case .away:
      Image(systemName: "iphone.slash")
        .font(.caption.weight(.bold))
        .foregroundStyle(WizardColor.ember)
        .offset(x: 10, y: -2)
    case .computer where !player.isComputer:
      Image(systemName: "cpu.fill")
        .font(.caption.weight(.bold))
        .foregroundStyle(WizardColor.amber)
        .offset(x: 10, y: -2)
    case .computer, .present, nil:
      EmptyView()
    }
  }

  private var spoken: String {
    var parts = [name]
    switch presence {
    case .away:
      parts.append(AppText.string("UI.MultiplayerLobby.Seat.PhoneOffline", fallback: "Phone offline"))
    case .computer:
      parts.append(AppText.string("UI.CardTable.Seat.Computer", fallback: "Computer"))
    case .present, nil:
      break
    }
    if let bet {
      parts.append(
        view.stage.isBeforeFirstTrick
          ? AppText.format("UI.CardTable.Bet.Accessibility", fallback: "Bet %lld", bet)
          : AppText.format("UI.CardTable.Tricks.Accessibility", fallback: "Bet %1$lld, tricks %2$lld", bet, wonTricks)
      )
    } else if view.seats[player.id]?.hasBet == true {
      parts.append(AppText.string("UI.CardTable.Bet.Sealed.Accessibility", fallback: "Secret bet"))
    } else {
      parts.append(AppText.string("UI.CardTable.Tricks.NoBet.Accessibility", fallback: "No bet yet"))
    }
    return parts.joined(separator: ", ")
  }
}

/// One small card for every trick, laid down next to each other and not quite straight.
private struct WonTricksPile: View {
  private static let width: CGFloat = 74

  let count: Int

  var body: some View {
    let step = count > 1 ? min(9, (Self.width - TableRing.wonCardWidth) / CGFloat(count - 1)) : 0
    ZStack {
      ForEach(0..<count, id: \.self) { index in
        CardBackView(width: TableRing.wonCardWidth)
          .rotationEffect(.degrees(index.isMultiple(of: 2) ? -6 : 7))
          .lyingOnTheTable()
          .offset(x: (CGFloat(index) - CGFloat(count - 1) / 2) * step)
          .transition(.opacity)
      }
    }
    .frame(width: Self.width, height: TableRing.wonCardWidth * TableRing.cardRatio)
    .animation(.snappy, value: count)
  }
}
