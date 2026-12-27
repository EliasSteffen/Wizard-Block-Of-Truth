import Foundation

/// Special cards of the Wizard anniversary editions. A game lists the ones in its deck (`Game.specialCards`).
///
/// Only `.bomb` and `.cloud` change the score sheet: the Bomb removes a trick from the round, the Cloud changes one
/// bet by 1. The others are played at the table; the app only explains them.
public enum SpecialCard: String, Codable, Sendable, Hashable, CaseIterable {
  case dragon
  case fairy
  case bomb
  case werewolf
  case juggler
  case cloud
  case shapeshifter
  case witch
  case vampire

  /// The seven cards of the 25-year edition. Games saved before single cards could be picked use this set.
  public static let edition25: Set<SpecialCard> = [.dragon, .fairy, .bomb, .werewolf, .juggler, .cloud, .shapeshifter]
  /// The nine cards of the 30-year edition.
  public static let edition30: Set<SpecialCard> = Set(SpecialCard.allCases)

  /// The card changes what the app has to record for a round.
  public var affectsScoreSheet: Bool {
    self == .bomb || self == .cloud
  }
}

extension Set where Element == SpecialCard {
  /// Stable display and storage order.
  public var sortedForDisplay: [SpecialCard] {
    SpecialCard.allCases.filter(contains)
  }
}
