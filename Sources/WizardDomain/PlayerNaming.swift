import Foundation

public enum PlayerNaming {
  /// The name is saved with the game, so it must not depend on the language the phone happens to run in:
  /// otherwise "Spieler 4" counts as a real person as soon as the app or another phone speaks English.
  private static let placeholderWords = ["en": "Player", "de": "Spieler"]

  public static func placeholderName(playerNumber: Int, languageCode: String? = nil) -> String {
    let word = languageCode.flatMap { placeholderWords[$0] } ?? "Player"
    return "\(word) \(playerNumber)"
  }

  /// "Player 4" stays a placeholder on every chair: seats can be reordered.
  public static func isPlaceholderName(_ name: String) -> Bool {
    let parts = name.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", omittingEmptySubsequences: false)
    guard parts.count == 2, let number = Int(parts[1]), (1...6).contains(number) else { return false }
    return placeholderWords.values.contains(String(parts[0])) && String(number) == parts[1]
  }
}
