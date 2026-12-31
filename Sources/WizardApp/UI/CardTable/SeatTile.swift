import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// Someone at the table: picture, name, bet and the tricks won so far as a small pile. Shines when it is their turn.
struct SeatTile: View {
  let player: Player
  let view: SeatView
  let presence: SeatPresence?
  let wonTricks: Int
  let isTurn: Bool
  /// Leads the next trick.
  let begins: Bool
  let isCompact: Bool

  @Environment(\.locale) private var locale

  private var name: String { TableTexts.label(of: player, in: view) }
  private var bet: Int? { view.round?.entries[player.id]?.bet }
  /// The bet before the Cloud changed it.
  private var oldBet: Int? { view.betChange.flatMap { $0.seat == player.id ? $0.old : nil } }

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
        if isTurn { TurnLight() }
      }
      .overlay(alignment: .top) {
        if begins {
          Text("UI.CardTable.Begins")
            .font(.caption2.weight(.heavy))
            .foregroundStyle(WizardColor.avatarInk)
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(WizardColor.beginner, in: Capsule())
            .fixedSize()
            .offset(y: -9)
            .transition(.scale.combined(with: .opacity))
        }
      }
      .scaleEffect(isTurn && !isCompact ? 1.1 : 1)
      Text(verbatim: name)
        .font(.caption.weight(.semibold))
        .foregroundStyle(isTurn ? WizardColor.onAccent : WizardColor.text)
        .padding(.horizontal, 8)
        .background {
          if isTurn { Capsule().fill(WizardColor.accent) }
        }
        .padding(.top, isCompact ? 1 : 3)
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
    .animation(.snappy, value: begins)
    .animation(.snappy, value: bet)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spoken))
    .accessibilityHint(Text("UI.GameSession.PlayerHistory.AccessibilityHint"))
    .accessibilityAddTraits(isTurn ? .isSelected : [])
  }

  /// "Bet 1", with the old number crossed out after the Cloud. A secret bet is only a seal.
  private var betLabel: some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text("UI.GameSession.Entry.Bet")
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
      if let oldBet {
        Text(verbatim: "\(oldBet)")
          .font(WizardFont.display(isCompact ? 14 : 16))
          .foregroundStyle(WizardColor.muted)
          .strikethrough()
      }
      if let bet {
        Text(verbatim: "\(bet)")
          .font(WizardFont.display(isCompact ? 17 : 20))
          .foregroundStyle(oldBet == nil ? WizardColor.text : WizardColor.accent)
          .contentTransition(.numericText())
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
      parts.append(AppText.string("UI.CardTable.Seat.Computer", fallback: "Bot"))
    case .present, nil:
      break
    }
    if begins {
      parts.append(AppText.string("UI.CardTable.Begins", fallback: "Start"))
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

/// Behind whoever everybody waits for: a bright edge from which a ring spreads again and again.
private struct TurnLight: View {
  @State private var isSpread = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if !reduceMotion {
        HexagonShape()
          .stroke(WizardColor.accent, lineWidth: 3)
          .scaleEffect(isSpread ? 1.8 : 1)
          .opacity(isSpread ? 0 : 1)
          .onAppear {
            withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { isSpread = true }
          }
      }
      HexagonShape()
        .fill(WizardColor.accent)
        .padding(-4)
        .shadow(color: WizardColor.accent, radius: 10)
    }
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
