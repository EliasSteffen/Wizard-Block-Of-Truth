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
  @State private var isRemindedToBet = false
  /// The round of the last reminder. One per round is enough.
  @State private var remindedRound: Int?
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

  /// The screen still shows what happened before.
  private var isPaused: Bool { presenter.isBehind(view) }
  private var showsResult: Bool { isRoundOver && !isPaused }
  private var isMyTurn: Bool { !isPaused && view.stage.waitingFor.contains(view.seat) }

  /// The numbers are on the screen and nothing covers them.
  private var isAskedForBet: Bool {
    guard case .bet = view.options else { return false }
    return !isPaused && table.isReady && sheet == nil
  }

  var body: some View {
    ScrollView {
      VStack(spacing: isCompact ? 8 : 10) {
        Group {
          banner()
          ForEach(awayPlayers, id: \.id) { awayNotice($0) }
          if showsResult {
            RoundResultView(view: view)
          } else if view.trump != nil {
            roundFacts
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        if !showsResult {
          TableRingView(
            snapshot: table.snapshot,
            players: players,
            scene: presenter.scene,
            wonTricks: wonTricks,
            waitingFor: isPaused ? [] : view.stage.waitingFor,
            choices: isPaused ? [] : view.options.trickCards,
            isCompact: isCompact,
            selection: $selection.trickCard,
            onTapPlayer: { sheet = .player($0) },
            onExplain: explain
          )
          // Takes the space the rest leaves.
          .frame(minHeight: isCompact ? 268 : presenter.scene == nil ? 293 : 320, maxHeight: 440)
          Group { notes }
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 8)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity, minHeight: showsResult ? nil : max(0, height - ownSideHeight), alignment: .top)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      ownSide
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { ownSideHeight = $0 }
    }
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
    .alert(TableTexts.prompt(for: view), isPresented: $isRemindedToBet) {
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
    .sensoryFeedback(.impact(weight: .medium), trigger: isMyTurn) { _, isMyTurn in isMyTurn }
    .sensoryFeedback(.impact(weight: .light), trigger: presenter.scene?.trick.plays.count) { _, count in
      (count ?? 0) > 0
    }
    .keepsScreenAwake(true)
    .reviewPromptOnGameFinish(gameId: view.game.id, isFinished: view.game.isFinished)
  }

  /// Everyone in the order they follow, beginning with the own seat.
  private var players: [Player] {
    let players = view.game.players
    guard let own = players.firstIndex(where: { $0.id == view.seat }) else { return players }
    return Array(players[own...] + players[..<own])
  }

  /// Tricks won in this round; `nil` as long as nobody has any.
  private var wonTricks: [UUID: Int]? {
    guard view.lastTrick != nil else { return nil }
    return Dictionary(uniqueKeysWithValues: players.map { ($0.id, presenter.wonTricks(of: $0.id, in: view)) })
  }

  // MARK: - Round

  /// Trump, before the first trick with what that means, then with the turned-up card and the suit to follow.
  private var roundFacts: some View {
    let isExplained = view.stage.isBeforeFirstTrick && !isPaused
    return HStack(spacing: 12) {
      if let card = view.turnedUp, !TableRingView.showsTurnedUp(in: view, scene: presenter.scene) {
        CardFaceView(card: card, width: 28)
          .onTapGesture { explain(card) }
          .accessibilityAddTraits(.isButton)
          .accessibilityAction(.default) { explain(card) }
      }
      if let trump = view.trump {
        HStack(spacing: 8) {
          suitMark(trump)
          fact(trump.name, title: "UI.GameSession.Header.Trump")
        }
        if isExplained {
          Text(verbatim: TableTexts.explanation(of: trump))
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
        }
      }
      Spacer(minLength: 0)
      if case .suit(let suit)? = presenter.scene?.trick.leadSuit {
        HStack(spacing: 8) {
          suitMark(suit.trump)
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
    .wizardCard(padding: isExplained ? 10 : 6)
  }

  private func suitMark(_ trump: Trump) -> some View {
    TrumpMark(trump: trump, size: 26)
      .overlay {
        if let suit = trump.suit {
          Image(systemName: suit.symbolName)
            .font(.system(size: 11))
            .foregroundStyle(WizardColor.avatarInk)
        }
      }
      .accessibilityHidden(true)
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
    if presenter.scene == nil, view.stage.isBeforeFirstTrick {
      handNotes
    }
    if let note = TableTexts.swapNote(for: view), !isPaused {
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

  /// What the special ones among the own cards do, while there is time to read.
  @ViewBuilder
  private var handNotes: some View {
    let cards = TableTexts.cardsToExplain(in: view.hand)
    if !cards.isEmpty {
      VStack(spacing: 10) {
        ForEach(cards, id: \.self) { card in
          CardNote(card: card, width: 40)
        }
      }
      .wizardCard(padding: 10)
    }
    if !view.hand.isEmpty {
      Text("UI.CardTable.Guide.Hint")
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
        .multilineTextAlignment(.center)
    }
  }

  private func explain(_ card: PlayingCard) {
    sheet = .guide(card)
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
      if !view.hand.isEmpty {
        HandView(
          cards: view.hand,
          choices: handChoices,
          selection: $selection.handCard,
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
      if view.stage == .finished, !isPaused {
        Button("UI.CardTable.FinalStandings", action: onShowFinalStandings)
          .buttonStyle(.wizardPrimary)
      } else {
        TableActionPanel(
          view: view,
          news: news,
          isResult: presenter.scene?.result != nil,
          isPaused: isPaused,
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
    .animation(.snappy, value: view.options)
  }

  /// What the last step on the table was.
  private var news: String? {
    guard let scene = presenter.scene else { return nil }
    if let result = scene.result { return TableTexts.result(of: result, in: view) }
    return scene.trick.plays.last.map { TableTexts.news(of: $0, in: view) }
  }

  /// While cards are played, one can be picked early. Before that a tap explains the card.
  private var handChoices: [PlayingCard]? {
    if let cards = view.options.handCards { return cards }
    return presenter.scene == nil ? nil : view.hand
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
    if !news.isEmpty {
      AccessibilityNotification.Announcement(news.joined(separator: ". ")).post()
    }
  }
}
