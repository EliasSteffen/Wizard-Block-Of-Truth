import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Someone at the table with what they bet. Glows when it is their turn.
struct SeatTile: View {
  let player: Player
  let view: SeatView
  let presence: SeatPresence?
  /// Tricks won in this round; `nil` as long as nobody has any.
  let wonTricks: Int?
  let isTurn: Bool
  /// Picture and name side by side.
  let isCompact: Bool

  @Environment(\.locale) private var locale

  private var name: String { TableTexts.label(of: player, in: view) }
  private var bet: Int? { view.round?.entries[player.id]?.bet }

  var body: some View {
    let header = isCompact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 1))
    VStack(spacing: 0) {
      header {
        PlayerBadge(
          player: player,
          players: view.game.players,
          name: name,
          size: isCompact ? 22 : 34,
          isDealer: view.round?.dealer == player.id
        )
        .overlay(alignment: .topTrailing) { presenceMark }
        Text(verbatim: name)
          .font(.caption.weight(.semibold))
          .foregroundStyle(WizardColor.text)
      }
      if view.seats[player.id]?.hasBet == true {
        betLabel
        if let wonTricks {
          wonLabel(wonTricks)
            .padding(.top, -2)
        }
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .padding(.horizontal, 5)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(WizardColor.raised, in: outline)
    .overlay { outline.strokeBorder(isTurn ? WizardColor.accent : WizardColor.line, lineWidth: isTurn ? 2.5 : 1) }
    .shadow(color: isTurn ? WizardColor.accent.opacity(0.55) : .clear, radius: 9)
    .scaleEffect(isTurn ? 1.05 : 1)
    .animation(.snappy, value: isTurn)
    .animation(.snappy, value: bet)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spoken))
    .accessibilityHint(Text("UI.GameSession.PlayerHistory.AccessibilityHint"))
    .accessibilityAddTraits(isTurn ? .isSelected : [])
  }

  private var outline: RoundedRectangle {
    RoundedRectangle(cornerRadius: 14, style: .continuous)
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
  }

  /// "Won 1", colored once the bet is hit or missed.
  private func wonLabel(_ won: Int) -> some View {
    let color = bet.map { won < $0 ? WizardColor.muted : won == $0 ? WizardColor.accent : WizardColor.ember }
    return HStack(spacing: 4) {
      Text("UI.GameSession.Entry.Won")
      Text(verbatim: "\(won)")
        .fontWeight(.bold)
        .contentTransition(.numericText(value: Double(won)))
    }
    .font(.caption)
    .foregroundStyle(color ?? WizardColor.muted)
    .animation(.snappy, value: won)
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
        wonTricks.map {
          AppText.format("UI.CardTable.Tricks.Accessibility", fallback: "Bet %1$lld, tricks %2$lld", bet, $0)
        } ?? AppText.format("UI.CardTable.Bet.Accessibility", fallback: "Bet %lld", bet)
      )
    } else if view.seats[player.id]?.hasBet == true {
      parts.append(AppText.string("UI.CardTable.Bet.Sealed.Accessibility", fallback: "Secret bet"))
    } else {
      parts.append(AppText.string("UI.CardTable.Tricks.NoBet.Accessibility", fallback: "No bet yet"))
    }
    return parts.joined(separator: ", ")
  }
}
