import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// What a game screen can ask the list of games to do.
struct GameNavigation {
  /// Set up a new game with the people and rules of a finished one.
  var rematch: @MainActor (Game) -> Void = { _ in }
}

private struct GameNavigationKey: EnvironmentKey {
  static let defaultValue: GameNavigation? = nil
}

extension EnvironmentValues {
  /// `nil` outside the list's navigation stack.
  var gameNavigation: GameNavigation? {
    get { self[GameNavigationKey.self] }
    set { self[GameNavigationKey.self] = newValue }
  }
}
