import Foundation

public enum PlayerNaming {
  /// The name is saved with the game, so it must not depend on the language the phone happens to run in:
  /// otherwise "Spieler 4" counts as a real person as soon as the app or another phone speaks English.
  private static let placeholderWords = ["en": "Player", "de": "Spieler"]

  public static func placeholderName(playerNumber: Int, languageCode: String? = nil) -> String {
    let word = languageCode.flatMap { placeholderWords[$0] } ?? "Player"
    return "\(word) \(playerNumber)"
  }

  public static func isPlaceholderName(_ name: String, playerNumber: Int) -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    return placeholderWords.values.contains { trimmed == "\($0) \(playerNumber)" }
  }
}
