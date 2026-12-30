import WizardDomain
import WizardNet

/// Names for the computer players. They are the same in every language.
enum ComputerNames {
  static let all = ["Merlin", "Morgana", "Circe", "Faust", "Nimue", "Prospero"]

  static func next(notIn players: [Player]) -> String {
    let free = all.first { !SeatNameRules.isTaken($0, in: players, excluding: []) }
    return free ?? PlayerNaming.placeholderName(playerNumber: players.count, languageCode: nil)
  }
}
