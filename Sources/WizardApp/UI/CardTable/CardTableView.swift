import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// The table with cards on the phones, the same screen for host and guests. Shows `CardTablePlaying.snapshot` and
/// sends moves; it knows no rules.
struct CardTableView<Banner: View>: View {
  let table: any CardTablePlaying
  /// Leaves the last round for the final standings.
  let onShowFinalStandings: () -> Void
  /// Connection problems.
  @ViewBuilder let banner: () -> Banner

  private enum SheetItem: Identifiable {
    case scoreSheet
    case player(UUID)

    var id: String {
      switch self {
      case .scoreSheet:
        return "scoreSheet"
      case .player(let id):
        return id.uuidString
      }
    }
  }

  @State private var presenter = TrickPresenter()
  @State private var selection = TableSelection()
  @State private var sheet: SheetItem?
  /// Small phones: everything above the hand is drawn smaller, so that the trick stays in sight.
  @State private var isCompact = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.locale) private var locale

  private var view: SeatView { table.view }

  /// The cards of the round are played and its points are on the score sheet.
  private var isRoundOver: Bool {
    switch view.stage {
    case .readyToDeal:
      return view.lastTrick != nil
    case .finished:
      return true
    default:
      return false
    }
  }

  /// A finished trick is still on show.
  private var isPaused: Bool { presenter.finishedTrick != nil }
  private var isMyTurn: Bool { !isPaused && view.stage.waitingFor.contains(view.seat) }

  var body: some View {
    ScrollView {
      VStack(spacing: isCompact ? 8 : 14) {
        banner()
        ForEach(awayPlayers, id: \.id) { awayNotice($0) }
        if isRoundOver, !isPaused {
          RoundResultView(view: view)
        } else {
          TableSeatsView(snapshot: table.snapshot, isCompact: isCompact) { sheet = .player($0) }
          if view.trump != nil || view.turnedUp != nil {
            roundFacts
          }
          middle
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 8)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom) { ownSide }
    .onGeometryChange(for: Bool.self) { $0.size.height < 700 } action: { isCompact = $0 }
    .wizardBackground()
    .navigationTitle(TableTexts.title(for: view))
    .inlineNavigationTitle()
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          sheet = .scoreSheet
        } label: {
          Label("UI.ScoreSheet.Title", systemImage: "tablecells")
        }
      }
    }
    .sheet(item: $sheet) { item in
      switch item {
      case .scoreSheet:
        ScoreSheetView(game: view.game, applyRoundEdit: nil)
      case .player(let id):
        PlayerRoundHistorySheet(game: view.game, playerId: id)
      }
    }
    .onChange(of: view, initial: true) { old, new in
      presenter.update(new)
      announce(from: old, to: new)
      if old.moment != new.moment || old.options != new.options {
        selection = TableSelection()
      }
    }
    .sensoryFeedback(.impact(weight: .medium), trigger: isMyTurn) { _, isMyTurn in isMyTurn }
    .sensoryFeedback(.impact(weight: .light), trigger: view.trick?.plays.count) { _, count in (count ?? 0) > 0 }
    .keepsScreenAwake(true)
    .reviewPromptOnGameFinish(gameId: view.game.id, isFinished: view.game.isFinished)
  }

  // MARK: - Middle

  /// The turned-up card, trump and the sum of the bets.
  private var roundFacts: some View {
    HStack(spacing: 12) {
      if let card = view.turnedUp {
        CardFaceView(card: card, width: isCompact ? 28 : 40)
      }
      if let trump = view.trump {
        HStack(spacing: 8) {
          TrumpMark(trump: trump, size: 26)
            .overlay {
              if let suit = trump.suit {
                Image(systemName: suit.symbolName)
                  .font(.system(size: 11))
                  .foregroundStyle(WizardColor.avatarInk)
              }
            }
            .accessibilityHidden(true)
          fact(trump.name, title: "UI.GameSession.Header.Trump")
        }
      }
      Spacer(minLength: 8)
      if let round = view.round, round.areAllBetsPlaced {
        fact(
          GameSessionScoreboardMetrics.progressText(
            round.entries.values.reduce(0) { $0 + ($1.bet ?? 0) },
            of: round.handSize
          ),
          title: "UI.GameSession.Header.Bets"
        )
      }
    }
    .wizardCard(padding: isCompact ? 6 : 10)
  }

  private func fact(_ value: String, title: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: value)
        .font(WizardFont.section)
        .foregroundStyle(WizardColor.text)
      Text(title)
        .font(.caption)
        .foregroundStyle(WizardColor.muted)
    }
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private var middle: some View {
    if let finished = presenter.finishedTrick {
      trick(finished.trick, winner: finished.nextLeader)
      Text(verbatim: TableTexts.result(of: finished, in: view))
        .font(.headline)
        .foregroundStyle(WizardColor.amber)
    } else {
      if let trick = view.trick {
        self.trick(trick)
      } else if !view.options.trickCards.isEmpty || isAfterTrick, let last = view.lastTrick {
        // Cloud, Juggler or Witch: the trick is over, but not everything it does.
        trick(last.trick, winner: last.nextLeader, choices: view.options.trickCards)
      } else if case .readyToDeal = view.stage {
        Illustration(name: "scene.emptyGames", width: 260, height: 168)
          .padding(.top, isCompact ? 0 : 40)
      }
      if let note = TableTexts.swapNote(for: view) {
        WizardNote(text: note)
      }
      if view.game.isForesightRound(at: view.roundIndex), case .bidding = view.stage {
        WizardNote(
          text: AppText.string(
            "UI.CardTable.Note.Foresight",
            fallback: "Foresight: you see everyone’s card but your own."
          )
        )
      }
    }
  }

  private var isAfterTrick: Bool {
    switch view.stage {
    case .changingBet, .passing, .exchanging:
      return true
    default:
      return false
    }
  }

  private func trick(_ trick: Trick, winner: UUID? = nil, choices: [PlayingCard] = []) -> some View {
    TrickView(
      trick: trick,
      players: view.game.players,
      winner: winner,
      choices: choices,
      maxCardWidth: isCompact ? 60 : 76,
      selection: $selection.trickCard
    )
  }

  // MARK: - Someone is gone

  private var awayPlayers: [Player] {
    guard view.stage != .finished else { return [] }
    return view.game.players.filter { $0.id != view.seat && table.snapshot.presence[$0.id] == .away }
  }

  private func awayNotice(_ player: Player) -> some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))
    return layout {
      Label {
        Text(verbatim: AppText.format("UI.CardTable.Away", fallback: "%@’s phone is not connected.", player.name))
          .font(.subheadline)
          .foregroundStyle(WizardColor.text)
      } icon: {
        Image(systemName: "iphone.slash")
          .foregroundStyle(WizardColor.ember)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let hosting = table.hosting {
        Button("UI.CardTable.Away.LetComputerPlay") { hosting.setStandIn(for: player.id, true) }
          .buttonStyle(.wizardCompact)
          .accessibilityHint(Text("UI.CardTable.Away.Hint"))
      }
    }
    .wizardCard(padding: 12)
  }

  // MARK: - Own side

  private var ownSide: some View {
    VStack(spacing: 10) {
      if !isRoundOver || isPaused {
        ownStatus
        if !view.hand.isEmpty {
          HandView(
            cards: view.hand,
            choices: isPaused ? nil : view.options.handCards,
            selection: $selection.handCard,
            onPlay: playFromHand
          )
        }
      }
      if let refusal = table.refusal {
        Text(verbatim: refusal)
          .font(.footnote)
          .foregroundStyle(WizardColor.ember)
          .multilineTextAlignment(.center)
      }
      if view.stage == .finished, !isPaused {
        Button("UI.CardTable.FinalStandings", action: onShowFinalStandings)
          .buttonStyle(.wizardPrimary)
      } else if !isPaused {
        TableActionPanel(
          view: view,
          selection: $selection,
          isEnabled: table.isReady,
          onDealForDealer: table.hosting.map { hosting in { hosting.dealForDealer() } },
          onSend: { table.send($0) }
        )
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .frame(maxWidth: 720)
    .frame(maxWidth: .infinity)
    .background(WizardColor.background)
  }

  private var ownStatus: some View {
    HStack(spacing: 10) {
      if let me = view.game.players.first(where: { $0.id == view.seat }) {
        PlayerBadge(
          player: me,
          players: view.game.players,
          size: 32,
          isDealer: view.round?.dealer == me.id
        )
        Text(verbatim: me.name)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      if let progress = TableTexts.progress(for: view) {
        Text(verbatim: progress)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      TricksOfBetLabel(view: view, seat: view.seat)
    }
    .accessibilityElement(children: .combine)
  }

  /// Second tap or drag: plays right away. Passing on and swapping always go through the button.
  private func playFromHand(_ card: PlayingCard) {
    guard !isPaused, table.isReady, view.options.allows(.play(card)) else {
      selection.handCard = card
      return
    }
    table.send(.play(card))
  }

  // MARK: - VoiceOver

  /// Reads out what the others play, because the focus stays on the own hand.
  private func announce(from old: SeatView, to new: SeatView) {
    var news: [String] = []
    let isNewTrick = new.lastTrick != nil && new.lastTrick?.trick != old.lastTrick?.trick
    let oldPlays = old.trick?.plays.count ?? 0
    let plays = isNewTrick ? new.lastTrick?.trick.plays ?? [] : new.trick?.plays ?? []
    if old.trick?.leader == plays.first?.seat || oldPlays == 0 {
      news += plays.dropFirst(oldPlays).filter { $0.seat != new.seat }.map {
        "\(TableTexts.name(of: $0.seat, in: new)): \(TableTexts.name(of: $0))"
      }
    }
    if isNewTrick, let trick = new.lastTrick {
      news.append(TableTexts.result(of: trick, in: new))
    }
    if !news.isEmpty {
      AccessibilityNotification.Announcement(news.joined(separator: ". ")).post()
    }
  }
}
