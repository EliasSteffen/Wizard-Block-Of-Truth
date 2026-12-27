import Foundation
#if canImport(WizardDomain)
import WizardDomain
#endif

/// What a new game starts with.
enum NewGamePreferences {
  static let rulesKey = "newGame.rules"
  /// Seats of a new game with several phones (Settings).
  static let seatCountKey = "newGame.defaultPlayerCount"

  /// The rules of the last game set up on this phone.
  static func lastRules(defaults: UserDefaults = .standard) -> GameRules {
    guard let data = defaults.data(forKey: rulesKey),
          let rules = try? JSONDecoder().decode(GameRules.self, from: data)
    else { return GameRulesPreset.anniversary.rules }
    return rules
  }

  static func saveRules(_ rules: GameRules, defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(rules), forKey: rulesKey)
  }

  static func defaultGameName(date: Date = .now, locale: Locale) -> String {
    date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
  }
}
