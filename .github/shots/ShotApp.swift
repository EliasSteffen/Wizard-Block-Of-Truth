import SwiftUI
import SwiftData

// Temporary: replaces WizardApp.swift in the screenshot workflow. One screen per launch, chosen by SHOT.

struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return (state >> 33) ^ state
  }
}

@MainActor
final class Demo {
  static var shared = Demo()
  let container: ModelContainer
  let people: [PlayerProfileEntity]
  var rng = SeededGenerator(state: 42)
  var games: [String: Game] = [:]
  var guestStore: MultiplayerGameStore?
  var keep: [Any] = []

  init() {
    container = try! ModelContainer(
      for: GameSnapshotEntity.self, PlayerProfileEntity.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    people = [
      PlayerProfileEntity(name: "Nora", avatar: .owl, color: .cyan),
      PlayerProfileEntity(name: "Max", avatar: .fox, color: .amber),
      PlayerProfileEntity(name: "Lea", avatar: .moon, color: .magenta),
      PlayerProfileEntity(name: "Tom", avatar: .dragon, color: .green),
      PlayerProfileEntity(name: "Alexandra", avatar: .potion, color: .violet),
    ]
    people.forEach { container.mainContext.insert($0) }
  }

  func players(_ names: [String]) -> [Player] {
    names.map { name in Player(id: UUID(), name: name, profileId: people.first { $0.name == name }?.id) }
  }

  func playRound(_ game: inout Game, bets: Bool = true, tricks: Bool = true, finalize: Bool = true) throws {
    let index = game.currentRoundIndex
    let hand = game.rounds[index].handSize
    var got = Dictionary(uniqueKeysWithValues: game.players.map { ($0.id, 0) })
    for _ in 0..<hand { got[game.players.randomElement(using: &rng)!.id]! += 1 }
    var wanted = got.mapValues { value in max(0, min(hand, value + [0, 0, 0, 1, -1, 1].randomElement(using: &rng)!)) }
    if wanted.values.reduce(0, +) == hand {
      let last = game.players.last!.id
      wanted[last] = wanted[last]! < hand ? wanted[last]! + 1 : wanted[last]! - 1
    }
    if bets { for p in game.players { try game.apply(.submitBet(playerId: p.id, roundIndex: index, bet: wanted[p.id]!)) } }
    if tricks { for p in game.players { try game.apply(.submitGot(playerId: p.id, roundIndex: index, got: got[p.id]!)) } }
    if finalize { try game.apply(.finalizeCurrentRound()) }
  }

  func make(_ name: String, _ names: [String], rules: GameRules, rounds: Int? = nil, mode: GameMode = .singlePhone) throws -> Game {
    let players = players(names)
    var game = try Game(id: UUID(), name: name, mode: mode, players: players, rules: rules)
    try game.apply(.startNewGame(startingDealer: players[0].id))
    var played = 0
    while !game.isFinished, rounds == nil || played < rounds! {
      try playRound(&game)
      played += 1
    }
    return game
  }

  func store(_ key: String, _ game: Game, daysAgo: Double) throws {
    games[key] = game
    let date = Date.now.addingTimeInterval(-daysAgo * 86400)
    container.mainContext.insert(
      GameSnapshotEntity(id: game.id, name: game.name, createdAt: date, updatedAt: date, gameJSON: try GameCodec.encode(game))
    )
  }

  func seed(empty: Bool) throws {
    guard !empty else {
      people.forEach { container.mainContext.delete($0) }
      return
    }
    let anniversary = GameRulesPreset.anniversary.rules
    let crew = ["Nora", "Max", "Lea", "Tom"]
    try store("over", make("Hüttenabend", crew, rules: GameRulesPreset.tournament.rules), daysAgo: 2)
    try store("f2", make("Sonntagsrunde", ["Max", "Nora", "Alexandra"], rules: anniversary), daysAgo: 9)
    try store("f3", make("Geburtstag", ["Lea", "Tom", "Max", "Nora", "Omi"], rules: anniversary), daysAgo: 30)
    try store("f4", make("Schnelle Runde", crew, rules: GameRules(length: .short(rounds: 5))), daysAgo: 60)
    var running = try make("27. Dez. 2026", crew, rules: anniversary, rounds: 6)
    try playRound(&running, bets: true, tricks: false, finalize: false)
    try store("tricks", running, daysAgo: 0.01)
    let fresh = try make("Freitag", crew, rules: anniversary, rounds: 5)
    try store("bets", fresh, daysAgo: 1)
    var secretRules = anniversary
    secretRules.bidding = .secret
    try store("sealed", make("Geheimrunde", crew, rules: secretRules, rounds: 3), daysAgo: 1.5)
    try store("six", make("Volle Runde", ["Nora", "Max", "Lea", "Tom", "Alexandra", "Omi"], rules: anniversary, rounds: 3), daysAgo: 3)
    let lobby = try Game(id: UUID(), name: "Mehrere Handys", mode: .multiPhone, players: players(crew.dropLast() + ["Spieler 4"]), rules: anniversary)
    try store("lobby", lobby, daysAgo: 0.5)
    try container.mainContext.save()
  }

  func startGuest(started: Bool, bets: Int) throws {
    let players = players(["Nora", "Max", "Lea", "Tom"])
    let game = try Game(id: UUID(), name: "Spieleabend", mode: .multiPhone, players: players, rules: GameRulesPreset.anniversary.rules)
    let transport = MockHostTransport()
    let host = HostSessionService(initialGame: game, sessionCode: "ABCD12", transport: transport, hostReservedPlayerId: players[0].id)
    host.reserveHostSlot(playerId: players[0].id, displayName: "Nora")
    try host.start()
    let guest = GuestSessionService(sessionCode: "ABCD12", transport: MockGuestTransport(host: transport))
    guest.onJoinLobby = { [weak guest] _ in try? guest?.claimPlayer(playerId: players[1].id, displayName: "Max") }
    guest.onSlotClaimed = { [weak self, weak guest] in
      guard let self, let guest, self.guestStore == nil else { return }
      self.guestStore = MultiplayerGameStore(sessionID: UUID(), guestSession: guest, playerId: players[1].id, setupPlayers: players)
    }
    try guest.connect()
    keep = [host, guest, transport]
    if started {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        try? host.startGame(startingDealer: players[1].id, gameConstraints: [.betSumNotEqualHandSize], playWithSpecialCards: true)
        for p in [0, 2, 3].prefix(bets) {
          _ = try? host.applyHostCommands([.submitBet(playerId: players[p].id, roundIndex: 0, bet: 0)])
        }
      }
    }
  }
}

struct Loaded<Content: View>: View {
  @Query private var profiles: [PlayerProfileEntity]
  @Query(sort: \GameSnapshotEntity.updatedAt, order: .reverse) private var snapshots: [GameSnapshotEntity]
  @State private var archive = GameArchive()
  @ViewBuilder var content: () -> Content
  var body: some View {
    Group {
      if archive.isLoaded { content() } else { Color.clear }
    }
    .environment(archive)
    .environment(\.profileDirectory, ProfileDirectory(profiles.map(\.profile)))
    .task {
      await archive.update(from: snapshots.map {
        .init(id: $0.id, name: $0.name, createdAt: $0.createdAt, updatedAt: $0.updatedAt, json: $0.gameJSON)
      })
    }
  }
}

struct GuestHost: View {
  let playing: Bool
  @State private var store: MultiplayerGameStore?
  var body: some View {
    NavigationStack {
      if let store {
        if playing { GuestGameSessionView(store: store) } else { GuestWaitingView(store: store) }
      } else {
        Text(verbatim: "waiting")
      }
    }
    .task {
      while store == nil {
        try? await Task.sleep(for: .milliseconds(100))
        store = Demo.shared.guestStore
      }
    }
  }
}

struct LobbyHost: View {
  @EnvironmentObject private var coordinator: MultiplayerCoordinator
  @State private var ready = false
  let game: Game
  var body: some View {
    NavigationStack {
      if ready { MultiplayerLobbyView(gameID: game.id) } else { Text(verbatim: "starting") }
    }
    .task {
      _ = try? coordinator.startHosting(
        gameID: game.id, modelContext: Demo.shared.container.mainContext,
        hostPlayerId: game.players[0].id, hostDisplayName: "Nora"
      )
      ready = true
    }
  }
}

struct RulesHost: View {
  @State private var rules = GameRulesPreset.anniversary.rules
  var body: some View { NavigationStack { RulesEditorView(rules: $rules, playerCount: 4, showsPresets: true) } }
}

struct Shot: Equatable {
  let name: String, language: String, scheme: String
  var file: String { "\(name).\(language).\(scheme)" }
}

@main
struct ShotApp: App {
  init() { WizardFont.applyToNavigationBars() }
  var body: some Scene { WindowGroup { Runner() } }
}

/// Shows one screen after the other and saves a picture of each.
struct Runner: View {
  @State private var shot: Shot?

  var body: some View {
    Group {
      if let shot { ShotScreen(shot: shot).id(shot.file) } else { Color.clear }
    }
    .task {
      let folder = URL(filePath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory())
      if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
        scene.sizeRestrictions?.minimumSize = CGSize(width: 402, height: 874)
        scene.sizeRestrictions?.maximumSize = CGSize(width: 402, height: 874)
        scene.titlebar?.titleVisibility = .hidden
        scene.titlebar?.toolbar = nil
      }
      try? await Task.sleep(for: .seconds(1))
      let list = try! String(contentsOf: folder.appending(path: "list.txt"), encoding: .utf8)
      for line in list.split(separator: "\n") {
        let parts = line.split(separator: " ").map(String.init)
        let next = Shot(name: parts[0], language: parts[1], scheme: parts[2])
        shot = nil
        UserDefaults.standard.set(next.language, forKey: "app.language")
        UserDefaults.standard.set(next.scheme, forKey: "app.colorScheme")
        let name = next.name.replacingOccurrences(of: "-end", with: "")
        let demo = Demo()
        Demo.shared = demo
        try! demo.seed(empty: name == "empty" || name == "players-empty")
        if name == "guest-wait" { try! demo.startGuest(started: false, bets: 0) }
        if name == "guest-bet" { try! demo.startGuest(started: true, bets: 2) }
        if name == "guest-last" { try! demo.startGuest(started: true, bets: 3) }
        try? await Task.sleep(for: .milliseconds(200))
        window?.overrideUserInterfaceStyle = next.scheme == "dark" ? .dark : .light
        shot = next
        try? await Task.sleep(for: .milliseconds(1300))
        capture(to: folder.appending(path: "\(next.file).jpg"))
        print(next.file, window?.bounds.size ?? .zero, Date.now)
      }
      try? Data().write(to: folder.appending(path: "done"))
    }
  }

  private var window: UIWindow? {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
  }

  private func capture(to url: URL) {
    guard let window else { return }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.5
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    try? image.jpegData(compressionQuality: 0.72)?.write(to: url)
  }
}

struct ShotScreen: View {
  @StateObject private var coordinator = MultiplayerCoordinator()
  private let shot: String
  private let toBottom: Bool
  private let german: Bool

  init(shot: Shot) {
    toBottom = shot.name.hasSuffix("-end")
    self.shot = toBottom ? String(shot.name.dropLast(4)) : shot.name
    german = shot.language == "de"
  }

  var body: some View {
    Group {
      if toBottom { screen.defaultScrollAnchor(.bottom) } else { screen }
    }
    .tint(WizardColor.accent)
    .environment(\.locale, Locale(identifier: german ? "de" : "en"))
    .environmentObject(coordinator)
    .modelContainer(Demo.shared.container)
  }

  private func game(_ key: String) -> Game { Demo.shared.games[key]! }
  private func session(_ key: String) -> some View {
    Loaded { NavigationStack { GameSessionView(gameId: game(key).id) } }
  }

  @ViewBuilder private var screen: some View {
    let demo = Demo.shared
    switch shot {
    case "players", "players-empty": Loaded { PlayersView() }
    case "rulebook": Loaded { RulebookView() }
    case "profile": Loaded { NavigationStack { PlayerProfileView(profileId: demo.people[0].id) } }
    case "editor": Loaded { ProfileEditorView(profile: demo.people[1].profile) }
    case "editor-new": Loaded { ProfileEditorView(suggestedName: "Omi") }
    case "new": Loaded { NewGameView(setup: NewGameSetup()) { _ in } }
    case "new-seated": Loaded { NewGameView(setup: NewGameSetup(repeating: game("over"))) { _ in } }
    case "rules": Loaded { RulesHost() }
    case "round-bets": session("bets")
    case "round-tricks": session("tricks")
    case "round-sealed": session("sealed")
    case "round-six": session("six")
    case "over": session("over")
    case "entry-bets":
      Loaded {
        ValueEntryView(
          flow: ValueEntryFlow(kind: .bets, game: game("bets"), playerIDs: game("bets").players.map(\.id))!,
          game: game("bets"), forecast: GameForecast(game: game("bets"), history: [game("over")])
        ) { _ in nil }
      }
    case "entry-tricks":
      Loaded {
        ValueEntryView(
          flow: ValueEntryFlow(kind: .wonTricks, game: game("tricks"), playerIDs: game("tricks").players.map(\.id))!,
          game: game("tricks")
        ) { _ in nil }
      }
    case "sealed": Loaded { SealedBetsView(game: game("sealed"), playerIDs: game("sealed").players.map(\.id)) { _ in nil } }
    case "cloud": Loaded { CloudCardView(game: game("tricks")) { _ in nil } }
    case "sheet": Loaded { ScoreSheetView(game: game("over"), applyRoundEdit: { _ in nil }) }
    case "history": Loaded { PlayerRoundHistorySheet(game: game("over"), playerId: game("over").players[0].id, applyRoundEdit: { _ in nil }) }
    case "correct": Loaded { RoundEditorView(game: game("tricks"), roundIndex: 3) { _ in nil } }
    case "orb": Loaded { OrbForecastSheet(game: game("tricks"), forecast: GameForecast(game: game("tricks"), history: [game("over"), game("f2")])!) }
    case "lobby": Loaded { LobbyHost(game: game("lobby")) }
    case "join": Loaded { JoinGameView { _ in } }
    case "guest-wait": Loaded { GuestHost(playing: false) }
    case "guest-bet", "guest-last": Loaded { GuestHost(playing: true) }
    case "settings": Loaded { SettingsView() }
    case "about": Loaded { NavigationStack { AboutInfoView() } }
    default: RootView()
    }
  }
}
