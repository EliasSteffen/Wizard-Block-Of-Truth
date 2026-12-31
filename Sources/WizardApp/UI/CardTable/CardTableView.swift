import SwiftUI
import WizardCardPlay
import WizardDomain
import WizardNet

/// The table with cards on the phones, the same screen for host and guests. Shows `CardTablePlaying.snapshot` and
/// sends moves; it knows no rules.
struct CardTableView<Banner: View>: View {
  let table: any CardTablePlaying
  /// Follows the result of the last round.
  let onShowFinalStandings: () -> Void
  /// Connection problems.
  @ViewBuilder let banner: () -> Banner

  private enum SheetItem: Identifiable {
    case scoreSheet
    case player(UUID)
    /// What the cards do, starting with the one that was tapped.
    case guide(PlayingCard?)

    var id: String {
      switch self {
      case .scoreSheet:
        return "scoreSheet"
      case .player(let id):
        return id.uuidString
      case .guide(let card):
        return "guide \(card?.code ?? "")"
      }
    }
  }

  @State private var presenter = TrickPresenter()
  @State private var selection = TableSelection()
  @State private var sheet: SheetItem?
  /// Of the whole screen between the bars.
  @State private var height: CGFloat = 720
  @State private var ownSideHeight: CGFloat = 240
  /// Of what is above and below the table.
  @State private var factsHeight: CGFloat = 60
  @State private var notesHeight: CGFloat = 0
  /// Of the table on the screen.
  @State private var tableFrame = CGRect.zero
  @State private var handCenters: [PlayingCard: CGPoint] = [:]
  @State private var isRemindedToBet = false
  /// The round of the last reminder. One per round is enough.
  @State private var remindedRound: Int?
  /// The round whose result was on show.
  @State private var closedResult: Int?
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

  /// Small phones: the places around the table are drawn smaller, so that the cards stay in sight.
  private var isCompact: Bool { height < 700 }

  private var spacing: CGFloat { isCompact ? 8 : 10 }

  /// The table takes the space the rest leaves. With large texts the screen scrolls.
  private var tableHeight: CGFloat {
    let free = (height - ownSideHeight - factsHeight - notesHeight - 2 * spacing - 16).rounded(.down)
    let hasCards = presenter.scene != nil || !TableRingView.showsTurnedUp(in: view, hasTrick: false)
    return min(max(free, isCompact ? 280 : hasCards ? 340 : 293), 480)
  }

  /// The deck is still in the middle.
  private var dealing: TrickPresenter.Dealing? { presenter.dealing(in: view) }

  /// The screen still shows what happened before.
  private var isPaused: Bool { presenter.isBehind(view) }
  private var showsResult: Bool { isRoundOver && !isPaused && closedResult != view.roundIndex }
  /// What this screen has shown to the end; `nil` while there is something to watch.
  private var shownView: SeatView? { isPaused || showsResult ? nil : view }
  /// Whose turn it is, once everything before has been shown. Dealing is nobody's turn, it happens by itself.
  private var waitingFor: [UUID] { isPaused || !view.stage.isDealt ? [] : view.stage.waitingFor }
  private var isMyTurn: Bool { waitingFor.contains(view.seat) }

  /// The numbers are on the screen and nothing covers them.
  private var isAskedForBet: Bool {
    guard case .bet = view.options else { return false }
    return !isPaused && table.isReady && sheet == nil
  }

  var body: some View {
    ScrollView {
      VStack(spacing: spacing) {
        VStack(spacing: spacing) {
          banner()
          ForEach(awayPlayers, id: \.id) { awayNotice($0) }
          if view.trump != nil || TableTexts.trumpNote(for: view) != nil {
            // Keeps its place until everyone has their cards.
            roundFacts
              .opacity(dealing == nil ? 1 : 0)
              .accessibilityHidden(dealing != nil)
          }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { factsHeight = $0 }
        TableRingView(
          snapshot: table.snapshot,
          players: players,
          dealing: dealing,
          hasTrick: presenter.scene != nil,
          heldCards: counts { presenter.heldCards(of: $0, in: view) },
          wonTricks: counts { presenter.wonTricks(of: $0, in: view) },
          waitingFor: waitingFor,
          beginner: isPaused && dealing == nil ? nil : view.beginner,
          isCompact: isCompact,
          onTapPlayer: { if !isPaused { sheet = .player($0) } },
          onExplain: explain
        )
        .frame(maxWidth: 460)
        .frame(height: tableHeight)
        .animation(.smooth(duration: 0.35), value: tableHeight)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TableSpace.name)) } action: { tableFrame = $0 }
        VStack(spacing: spacing) { notes }
          .opacity(dealing == nil ? 1 : 0)
          .accessibilityHidden(dealing != nil)
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { notesHeight = $0 }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 8)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      ownSide
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { ownSideHeight = $0 }
    }
    .overlay {
      TrickView(
        scene: presenter.scene,
        view: view,
        players: players,
        tableFrame: tableFrame,
        handCenters: handCenters,
        handCardWidth: handCardWidth,
        choices: isPaused ? [] : view.options.trickCards,
        isCompact: isCompact,
        selection: $selection.trickCard,
        onExplain: explain
      )
    }
    .contentShape(Rectangle())
    // Wherever the tap lands: it ends the animation. Later, so that whatever was tapped still finds the table paused.
    .simultaneousGesture(TapGesture().onEnded { Task { presenter.skip() } }, isEnabled: isPaused)
    .overlay {
      if showsResult {
        RoundResultView(view: view, onClose: closeResult)
          .transition(.opacity)
      }
    }
    .animation(.smooth(duration: 0.3), value: showsResult)
    .coordinateSpace(.named(TableSpace.name))
    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    .wizardBackground()
    .navigationTitle(TableTexts.title(for: view))
    .inlineNavigationTitle()
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          sheet = .guide(nil)
        } label: {
          Label("UI.CardTable.Guide.Title", systemImage: "questionmark")
        }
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
      case .guide(let card):
        CardGuideView(specialCards: view.game.specialCards, focus: card)
      }
    }
    .task(id: isAskedForBet) {
      guard isAskedForBet else {
        isRemindedToBet = false
        return
      }
      guard remindedRound != view.roundIndex, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
      remindedRound = view.roundIndex
      isRemindedToBet = true
    }
    .alert(TableTexts.prompt(for: view) ?? "", isPresented: $isRemindedToBet) {
      Button("UI.Common.OK", role: .cancel) {}
    } message: {
      Text("UI.CardTable.BetReminder")
    }
    .onChange(of: view, initial: true) { old, new in
      presenter.update(new)
      announce(from: old, to: new)
      if old.moment != new.moment || old.options != new.options {
        selection = selection.carried(to: new)
      }
    }
    .onChange(of: shownView, initial: true) { _, shown in
      if let shown { table.screenDidShow(shown) }
    }
    .onChange(of: isMyTurn) { _, isMyTurn in
      guard isMyTurn else { return }
      AccessibilityNotification.Announcement(AppText.string("UI.CardTable.You.Play", fallback: "Your turn")).post()
    }
    .onAppear { table.screenDidChange(isOpen: true) }
    .onDisappear { table.screenDidChange(isOpen: false) }
    .sensoryFeedback(.impact(weight: .medium), trigger: isMyTurn) { _, isMyTurn in isMyTurn }
    .sensoryFeedback(.impact(weight: .light), trigger: presenter.scene?.trick.plays.count) { _, count in
      (count ?? 0) > 0
    }
    .sensoryFeedback(.impact(weight: .light), trigger: dealing?.cards(of: view.seat)) { _, count in (count ?? 0) > 0 }
    .keepsScreenAwake(true)
    .reviewPromptOnGameFinish(gameId: view.game.id, isFinished: view.game.isFinished)
  }

  /// Everyone in the order they follow, beginning with the own seat.
  private var players: [Player] {
    let players = view.game.players
    guard let own = players.firstIndex(where: { $0.id == view.seat }) else { return players }
    return Array(players[own...] + players[..<own])
  }

  private func counts(_ count: (UUID) -> Int) -> [UUID: Int] {
    Dictionary(uniqueKeysWithValues: players.map { ($0.id, count($0.id)) })
  }

  private var handCardWidth: CGFloat { HandView.cardWidth(for: view.hand.count, isCompact: isCompact) }

  // MARK: - Round

  /// Trump, before the first trick with who picked it, then with the turned-up card and the suit to follow.
  private var roundFacts: some View {
    HStack(spacing: 12) {
      if let card = view.turnedUp, !TableRingView.showsTurnedUp(in: view, hasTrick: presenter.scene != nil) {
        CardFaceView(card: card, width: 28)
          .onTapGesture { explain(card) }
          .accessibilityAddTraits(.isButton)
          .accessibilityAction(.default) { explain(card) }
      }
      if let trump = view.trump {
        HStack(spacing: 8) {
          SuitMark(trump: trump, size: 26)
            .accessibilityHidden(true)
          fact(trump.name, title: "UI.GameSession.Header.Trump")
        }
      }
      if let note = TableTexts.trumpNote(for: view) {
        Text(verbatim: note)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(WizardColor.text)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      if case .suit(let suit)? = presenter.scene?.trick.leadSuit {
        HStack(spacing: 8) {
          SuitMark(trump: suit.trump, size: 26)
            .accessibilityHidden(true)
          fact(suit.trump.name, title: "UI.CardTable.LeadSuit")
        }
        Spacer(minLength: 0)
      }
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
    .wizardCard(padding: view.stage.isBeforeFirstTrick ? 10 : 6)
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
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .accessibilityElement(children: .combine)
  }

  /// What there is to know besides the cards on the table.
  @ViewBuilder
  private var notes: some View {
    if !isPaused, !isRoundOver {
      if let note = TableTexts.cloudNote(for: view) {
        WizardNote(text: note)
      }
      if let note = TableTexts.witchNote(for: view) {
        WizardNote(text: note)
      }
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

  private func explain(_ card: PlayingCard) {
    if !isPaused { sheet = .guide(card) }
  }

  private func closeResult() {
    closedResult = view.roundIndex
    if view.stage == .finished { onShowFinalStandings() }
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
      if view.hand.isEmpty {
        // As high as with cards.
        Color.clear
          .frame(height: handCardWidth * TableRing.cardRatio)
      } else {
        HandView(
          cards: view.hand,
          dealtCount: dealing?.cards(of: view.seat) ?? view.hand.count,
          choices: handChoices,
          canPlay: canPlay,
          cardWidth: handCardWidth,
          deck: CGPoint(x: tableFrame.midX, y: tableFrame.midY),
          selection: $selection.handCard,
          centers: $handCenters,
          onPlay: playFromHand,
          onExplain: explain
        )
      }
      if let refusal = table.refusal {
        Text(verbatim: refusal)
          .font(.footnote)
          .foregroundStyle(WizardColor.ember)
          .multilineTextAlignment(.center)
      }
      TableActionPanel(
        view: view,
        isPaused: isPaused,
        selection: selection,
        isEnabled: table.isReady,
        onSend: { table.send($0) }
      )
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .frame(maxWidth: 720)
    .frame(maxWidth: .infinity)
    .background(WizardColor.background)
    .overlay(alignment: .top) {
      if isMyTurn { TurnEdge() }
    }
    .animation(.snappy, value: view.options)
  }

  /// While cards are played, one can be picked early. Before that a tap explains the card.
  private var handChoices: [PlayingCard]? {
    if let cards = view.options.handCards { return cards }
    return presenter.scene == nil ? nil : view.hand
  }

  private var canPlay: Bool {
    guard let card = selection.handCard else { return false }
    return !isPaused && table.isReady && view.options.allows(.play(card))
  }

  /// Second tap or drag: plays right away. Passing on and swapping always go through the button.
  private func playFromHand(_ card: PlayingCard) {
    if view.options == .nothing {
      selection.handCard = selection.handCard == card ? nil : card
    } else if !isPaused, table.isReady, view.options.allows(.play(card)) {
      table.send(.play(card))
    } else {
      selection.handCard = card
    }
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
    if new.betChange != old.betChange, let note = TableTexts.cloudNote(for: new) {
      news.append(note)
    }
    if !news.isEmpty {
      AccessibilityNotification.Announcement(news.joined(separator: ". ")).post()
    }
  }
}

/// Lights up the edge of the own side while it is the own turn.
private struct TurnEdge: View {
  var body: some View {
    LinearGradient(
      colors: [WizardColor.accent.opacity(0), WizardColor.accent, WizardColor.accent.opacity(0)],
      startPoint: .leading, endPoint: .trailing
    )
    .frame(height: 3)
    .shadow(color: WizardColor.accent, radius: 8)
    .transition(.opacity)
    .accessibilityHidden(true)
  }
}
