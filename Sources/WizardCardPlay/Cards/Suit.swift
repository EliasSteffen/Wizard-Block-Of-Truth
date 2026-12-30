import WizardDomain

/// The four colors of the number cards. `Trump` is the same plus "none" and is what the score sheet stores.
public enum Suit: String, Codable, CaseIterable, Hashable, Sendable {
  case blue
  case red
  case green
  case yellow

  public var trump: Trump {
    switch self {
    case .blue:
      return .blue
    case .red:
      return .red
    case .green:
      return .green
    case .yellow:
      return .yellow
    }
  }
}

extension Trump {
  /// `nil` without a trump suit.
  public var suit: Suit? {
    Suit.allCases.first { $0.trump == self }
  }
}
