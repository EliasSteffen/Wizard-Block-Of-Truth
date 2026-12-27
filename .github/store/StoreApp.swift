import SwiftUI
import SwiftData

// Temporary: replaces WizardApp.swift while the App Store screenshots are taken. The real app with example data.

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
    var wanted: [UUID: Int] = [:]
    for p in game.players {
      let value = got[p.id]!
      wanted[p.id] = max(0, min(hand, value + [0, 0, 0, 0, 1, -1].randomElement(using: &rng)!))
    }
    if wanted.values.reduce(0, +) == hand {
      let last = game.players.last!.id
      wanted[last] = wanted[last]! < hand ? wanted[last]! + 1 : wanted[last]! - 1
    }
    try game.apply(.setTrump(roundIndex: index, trump: Trump.allCases[(index * 2 + 1) % 5]))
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
    let german = Locale.preferredLanguages.first?.hasPrefix("de") == true
    func name(_ de: String, _ en: String) -> String { german ? de : en }
    let anniversary = GameRulesPreset.anniversary.rules
    let crew = ["Nora", "Max", "Lea", "Tom"]
    rng = SeededGenerator(state: UInt64(ProcessInfo.processInfo.environment["SEED"] ?? "") ?? 42)
    try store("over", make(name("Hüttenabend", "Cabin night"), crew, rules: GameRulesPreset.tournament.rules), daysAgo: 2)
    try store("f2", make(name("Sonntagsrunde", "Sunday club"), ["Max", "Nora", "Alexandra"], rules: anniversary), daysAgo: 9)
    try store("f3", make(name("Geburtstag", "Birthday"), ["Lea", "Tom", "Max", "Nora", "Alexandra"], rules: anniversary), daysAgo: 30)
    try store("f4", make(name("Schnelle Runde", "Quick one"), crew, rules: GameRules(length: .short(rounds: 5))), daysAgo: 60)
    try store("f5", make(name("Ferienhaus", "Beach house"), ["Tom", "Alexandra", "Lea", "Max"], rules: anniversary), daysAgo: 75)
    var running = try make(name("Spieleabend", "Game night"), crew, rules: anniversary, rounds: 6)
    try playRound(&running, bets: true, tricks: false, finalize: false)
    try store("tricks", running, daysAgo: 0.01)
    try store("bets", make(name("Freitagsrunde", "Friday table"), crew, rules: anniversary, rounds: 5), daysAgo: 1)
    if ProcessInfo.processInfo.environment["SCREEN"] == "guests" {
      try store("g1", make("Card club", ["Ida", "Paul", "Rosa"], rules: anniversary), daysAgo: 0.1)
    }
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
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
        try? host.startGame(startingDealer: players[1].id, gameConstraints: [.betSumNotEqualHandSize], playWithSpecialCards: true)
        _ = host.applyHostCommands([.setTrump(roundIndex: 0, trump: .red)])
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

@main
struct StoreApp: App {
  @AppStorage("app.colorScheme") private var colorSchemeRaw: String = AppColorScheme.system.rawValue
  @StateObject private var coordinator = MultiplayerCoordinator()

  init() {
    WizardFont.applyToNavigationBars()
    try! Demo.shared.seed(empty: false)
  }

  static var isGuest: Bool { ProcessInfo.processInfo.environment["SCREEN"] == "guest" }

  var body: some Scene {
    WindowGroup {
      Group {
        if Self.isGuest {
          Loaded { GuestHost(playing: true) }
            .task {
              try? await Task.sleep(for: .seconds(3))
              try! Demo.shared.startGuest(started: true, bets: 2)
            }
        } else {
          RootView()
        }
      }
      .tint(WizardColor.accent)
      .preferredColorScheme(AppColorScheme(rawValue: colorSchemeRaw)?.colorScheme)
      .environment(\.locale, AppLanguage.system.locale)
      .environmentObject(coordinator)
      .modelContainer(Demo.shared.container)
    }
  }
}
