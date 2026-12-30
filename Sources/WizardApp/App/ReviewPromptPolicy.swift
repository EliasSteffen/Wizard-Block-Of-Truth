import Foundation

/// Decides when to ask for an App Store rating after a game finishes.
///
/// Rules: every game counts at most once (finished game ids are persisted), a review is requested only once
/// at least `minimumFinishedGames` distinct games were finished on this device, at most once per app version
/// (`CFBundleShortVersionString`), and not within `minimumPause` after the last request. iOS shows the prompt at
/// most three times in 365 days; the pause keeps quick releases from using these up.
struct ReviewPromptPolicy {
  static let minimumFinishedGames = 2

  /// Time between two requests, also across app versions.
  static let minimumPause: TimeInterval = 60 * 24 * 60 * 60

  /// Delay between the final scoreboard appearing and the system review prompt.
  static let requestDelay: Duration = .milliseconds(1500)

  enum DefaultsKey {
    static let finishedGameIDs = "reviewPrompt.finishedGameIDs"
    static let lastPromptedVersion = "reviewPrompt.lastPromptedVersion"
    /// Missing after a request by app 1.3 or older: then only the version rule applies.
    static let lastPromptedDate = "reviewPrompt.lastPromptedDate"
  }

  private let defaults: UserDefaults
  private let appVersion: String?
  private let now: () -> Date

  init(
    defaults: UserDefaults = .standard,
    appVersion: String? = AppStoreInfo.currentAppVersion,
    now: @escaping () -> Date = { Date() }
  ) {
    self.defaults = defaults
    self.appVersion = appVersion
    self.now = now
  }

  /// Number of distinct games recorded as finished on this device.
  var finishedGameCount: Int {
    finishedGameIDs.count
  }

  /// Records `gameId` as finished (only the first time) and returns whether a review should be requested now.
  /// When `true` is returned, the current app version and time are marked as prompted.
  @discardableResult
  func recordFinishedGame(_ gameId: UUID) -> Bool {
    var ids = finishedGameIDs
    let idString = gameId.uuidString
    guard !ids.contains(idString) else { return false }
    ids.append(idString)
    defaults.set(ids, forKey: DefaultsKey.finishedGameIDs)

    guard ids.count >= Self.minimumFinishedGames else { return false }
    guard let appVersion, !appVersion.isEmpty else { return false }
    guard defaults.string(forKey: DefaultsKey.lastPromptedVersion) != appVersion else { return false }

    let requestDate = now()
    guard !isPausing(at: requestDate) else { return false }

    defaults.set(appVersion, forKey: DefaultsKey.lastPromptedVersion)
    defaults.set(requestDate, forKey: DefaultsKey.lastPromptedDate)
    return true
  }

  private func isPausing(at date: Date) -> Bool {
    guard let lastRequest = defaults.object(forKey: DefaultsKey.lastPromptedDate) as? Date else { return false }
    // A negative interval means the clock was moved back; don't wait for it to catch up.
    return (0..<Self.minimumPause).contains(date.timeIntervalSince(lastRequest))
  }

  private var finishedGameIDs: [String] {
    defaults.stringArray(forKey: DefaultsKey.finishedGameIDs) ?? []
  }
}
