import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

@MainActor
struct GameSessionScoreboardOptions {
  var onPlayerCardTap: ((UUID) -> Void)?
  var onBetChipTap: ((UUID) -> Void)?
  var onWonChipTap: (() -> Void)?
  /// Per-player won-tricks chip (multi-phone host: edit one player's value). Wins over `onWonChipTap` when set.
  var onWonChipTapForPlayer: ((UUID) -> Void)?

  static let readOnly = GameSessionScoreboardOptions()
}

/// Progress of the game and the numbers everyone asks for: cards, bets so far, dealer.
struct GameSessionHeaderView: View {
  let game: Game
  /// Change who deals (host and single-phone games).
  var onDealerTap: (() -> Void)?
  /// Note the trump (host and single-phone games). Everyone else sees it once it is noted.
  var onTrumpTap: (() -> Void)?

  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(spacing: 12) {
      RoundMarks(finished: game.rounds.filter(\.isFinalized).count, total: game.totalRoundsPlanned)
      if let round = game.currentRound {
        if dynamicTypeSize.isAccessibilitySize {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { facts(round: round) }
        } else {
          HStack(alignment: .top, spacing: 8) { facts(round: round) }
        }
      }
    }
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private func facts(round: Round) -> some View {
    fact(value: "\(round.handSize)", titleKey: "UI.GameSession.Header.Cards")
    betsFact(round: round)
    dealerFact(round: round)
    trumpFact(round: round)
  }

  @ViewBuilder
  private func trumpFact(round: Round) -> some View {
    if let onTrumpTap {
      Button(action: onTrumpTap) {
        trumpValue(round.trump).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    } else if round.trump != nil {
      trumpValue(round.trump)
    }
  }

  private func trumpValue(_ trump: Trump?) -> some View {
    fact(
      value: trump?.name ?? AppText.string("UI.Trump.Choose", fallback: "choose"),
      titleKey: "UI.GameSession.Header.Trump",
      color: trump == nil ? WizardColor.accent : WizardColor.text,
      trump: trump
    )
  }

  @ViewBuilder
  private func dealerFact(round: Round) -> some View {
    let dealer = fact(value: dealerName(of: round), titleKey: "UI.GameSession.Header.Dealer")
    if let onDealerTap {
      Button(action: onDealerTap) {
        dealer.contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("UI.GameSession.ArrangeTable")
    } else {
      dealer
    }
  }

  @ViewBuilder
  private func betsFact(round: Round) -> some View {
    if game.areBetsRevealed(inRoundAt: game.currentRoundIndex) {
      fact(
        value: GameSessionScoreboardMetrics.progressText(
          round.entries.values.reduce(0) { $0 + ($1.bet ?? 0) },
          of: round.handSize
        ),
        titleKey: "UI.GameSession.Header.Bets"
      )
    } else {
      fact(
        value: GameSessionScoreboardMetrics.progressText(
          round.entries.values.filter { $0.bet != nil }.count,
          of: game.players.count
        ),
        titleKey: "UI.GameSession.Header.SealedBets"
      )
    }
  }

  private func fact(
    value: String,
    titleKey: LocalizedStringKey,
    color: Color = WizardColor.text,
    trump: Trump? = nil
  ) -> some View {
    VStack(spacing: 2) {
      HStack(spacing: 5) {
        if let trump {
          TrumpMark(trump: trump, size: 14)
            .accessibilityHidden(true)
        }
        Text(verbatim: value)
          .font(WizardFont.section)
          .foregroundStyle(color)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      }
      Text(titleKey)
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }

  private func dealerName(of round: Round) -> String {
    game.players.first { $0.id == round.dealer }?.name
      ?? AppText.string("UI.Common.EmptyValue", fallback: "—")
  }
}

/// Everyone's place, score and values of the open round, best first.
struct GameSessionScoreboardView: View {
  let game: Game
  let totals: [UUID: Int]
  var options: GameSessionScoreboardOptions = .readOnly

  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let standings = game.standings
    let hasScores = game.rounds.contains(where: \.isFinalized)

    VStack(spacing: 12) {
      ForEach(standings) { standing in
        row(standing, isLeader: hasScores && standing.place == 1)
          .accessibilityElement(children: .contain)
      }
    }
    .animation(.snappy, value: standings.map(\.id))
  }

  private var showsWonTricks: Bool {
    game.currentRound?.showsWonTricks(isEditable: options.onWonChipTapForPlayer != nil) ?? false
  }

  private func row(_ standing: Standing, isLeader: Bool) -> some View {
    let isLarge = dynamicTypeSize.isAccessibilitySize
    let layout = isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(spacing: 8))
    return layout {
      identity(standing, isLeader: isLeader)
      if !game.isFinished {
        HStack(spacing: 6) {
          chip(.bet, standing.player)
          if showsWonTricks {
            chip(.wonTricks, standing.player)
          }
        }
      }
      Text(verbatim: GameSessionScoreboardMetrics.scoreText(standing.score))
        .font(WizardFont.score)
        .foregroundStyle(isLeader ? WizardColor.amber : WizardColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .contentTransition(.numericText(value: Double(standing.score)))
        .frame(minWidth: 50, alignment: isLarge ? .leading : .trailing)
        .accessibilityLabel(
          Text(verbatim: AppText.format("UI.GameSession.Score.Accessibility", fallback: "%lld points", standing.score))
        )
    }
    .wizardCard(padding: 12)
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .modifier(PlayerCardTapModifier(playerId: standing.player.id, onTap: options.onPlayerCardTap))
  }

  private func identity(_ standing: Standing, isLeader: Bool) -> some View {
    HStack(spacing: 12) {
      PlayerBadge(
        player: standing.player,
        players: game.players,
        size: 46,
        isLeader: isLeader,
        isDealer: !game.isFinished && game.currentRound?.dealer == standing.player.id
      )
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: standing.player.name)
          .font(.headline)
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        // Everybody would be first before a round is scored.
        if game.rounds.contains(where: \.isFinalized) {
          placeAndDelta(standing)
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(options.onPlayerCardTap == nil ? [] : .isButton)
    .accessibilityHint(options.onPlayerCardTap == nil
      ? Text(verbatim: "")
      : Text("UI.GameSession.PlayerHistory.AccessibilityHint"))
    .accessibilityAction {
      options.onPlayerCardTap?(standing.player.id)
    }
  }

  private func placeAndDelta(_ standing: Standing) -> Text {
    let place = Text(verbatim: GameSessionScoreboardMetrics.placeText(standing.place))
    guard let delta = GameSessionScoreboardMetrics.lastFinalizedDelta(for: standing.player.id, in: game) else {
      return place
    }
    let change = Text(verbatim: GameSessionScoreboardMetrics.pointsText(delta))
      .fontWeight(.semibold)
      .foregroundStyle(GameSessionScoreboardMetrics.pointsColor(delta))
    return Text("\(place) · \(change)")
  }

  // MARK: - Values of the open round

  private enum ChipKind {
    case bet
    case wonTricks
  }

  private func chip(_ kind: ChipKind, _ player: Player) -> some View {
    let values = game.scoreboardDisplayValues(for: player.id)
    let value = kind == .bet ? values.bet : values.got
    let isSealed = kind == .bet && value != nil && !game.areBetsRevealed(inRoundAt: game.currentRoundIndex)
    let titleKey: LocalizedStringKey = kind == .bet ? "UI.GameSession.Entry.Bet" : "UI.GameSession.Entry.Won"
    let hintKey: LocalizedStringKey = switch kind {
    case .bet:
      "UI.GameSession.Score.Chip.EditBets.AccessibilityHint"
    case .wonTricks:
      options.onWonChipTapForPlayer == nil
        ? "UI.GameSession.Score.Chip.EditWonTricks.AccessibilityHint"
        : "UI.GameSession.Score.Chip.EditSingleWon.AccessibilityHint"
    }
    let action = kind == .bet ? options.onBetChipTap.map { handler in { handler(player.id) } } : wonAction(player.id)

    return Button {
      action?()
    } label: {
      VStack(spacing: 2) {
        if isSealed {
          Glyph("sealed", size: 20)
            .foregroundStyle(WizardColor.amber)
        } else {
          Text(verbatim: value.map(String.init) ?? "–")
            .font(WizardFont.section)
            .foregroundStyle(valueColor(kind, values))
        }
        Text(titleKey)
          .font(.caption2)
          .foregroundStyle(WizardColor.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .frame(minWidth: 46, minHeight: 50)
      .padding(.horizontal, 2)
      .background(WizardColor.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    .buttonStyle(.plain)
    .allowsHitTesting(action != nil)
    .accessibilityRemoveTraits(action == nil ? .isButton : [])
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(titleKey))
    .accessibilityValue(
      isSealed
        ? Text("UI.GameSession.Entry.Sealed")
        : Text(verbatim: value.map(String.init) ?? AppText.string("UI.Common.EmptyValue", fallback: "—"))
    )
    .accessibilityHint(action == nil ? Text(verbatim: "") : Text(hintKey))
  }

  /// Won tricks turn cyan when they match the bet and ember when they don't (once both may be seen).
  private func valueColor(_ kind: ChipKind, _ values: (bet: Int?, got: Int?)) -> Color {
    guard kind == .wonTricks, let bet = values.bet, let got = values.got,
          game.areBetsRevealed(inRoundAt: game.currentRoundIndex)
    else { return WizardColor.text }
    return bet == got ? WizardColor.accent : WizardColor.ember
  }

  /// Won-tricks chip: the per-player handler (multi-phone host) or the shared one (single-phone: whole round).
  private func wonAction(_ playerId: UUID) -> (() -> Void)? {
    if let perPlayer = options.onWonChipTapForPlayer {
      return { perPlayer(playerId) }
    }
    return options.onWonChipTap
  }
}

private struct PlayerCardTapModifier: ViewModifier {
  let playerId: UUID
  let onTap: ((UUID) -> Void)?

  func body(content: Content) -> some View {
    if let onTap {
      content.onTapGesture { onTap(playerId) }
    } else {
      content
    }
  }
}

enum GameSessionScoreboardMetrics {
  static func activeRoundNumber(for game: Game) -> Int {
    guard !game.rounds.isEmpty else { return 0 }
    return min(game.currentRoundIndex + 1, game.totalRoundsPlanned)
  }

  /// "Round 7 of 15"
  static func roundTitle(for game: Game) -> String {
    AppText.format(
      "UI.GameSession.RoundTitle",
      fallback: "Round %1$lld of %2$lld",
      max(1, activeRoundNumber(for: game)),
      game.totalRoundsPlanned
    )
  }

  /// "5 of 7"
  static func progressText(_ value: Int, of total: Int) -> String {
    AppText.format("UI.GameSession.Progress", fallback: "%1$lld of %2$lld", value, total)
  }

  /// "1st"
  static func placeText(_ place: Int) -> String {
    switch place {
    case 1:
      return AppText.string("UI.Place.1", fallback: "1st")
    case 2:
      return AppText.string("UI.Place.2", fallback: "2nd")
    case 3:
      return AppText.string("UI.Place.3", fallback: "3rd")
    default:
      return AppText.format("UI.Place.Other", fallback: "%lldth", place)
    }
  }

  /// "120" / "−20"
  static func scoreText(_ score: Int) -> String {
    score < 0 ? "−\(abs(score))" : "\(score)"
  }

  /// "+30" / "−20"
  static func pointsText(_ points: Int) -> String {
    points < 0 ? "−\(abs(points))" : "+\(points)"
  }

  static func pointsColor(_ points: Int) -> Color {
    points < 0 ? WizardColor.ember : WizardColor.accent
  }

  static func lastFinalizedDelta(for playerId: UUID, in game: Game) -> Int? {
    guard let round = game.rounds.last(where: \.isFinalized) else { return nil }
    return round.entries[playerId].flatMap { try? $0.pointsDelta() }
  }
}
