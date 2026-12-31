import Foundation
import Observation
import WizardCardPlay
import WizardNet

/// What the table screen talks to. It looks the same to the host and to guests: a view of the table from one seat and
/// a way to act there.
@MainActor
protocol CardTablePlaying: AnyObject, Observable {
  var snapshot: TableSnapshot { get }
  /// Moves arrive right now: connected, and no other move is waiting for its answer.
  var isReady: Bool { get }
  /// Why the last move did not count, as a text for the player. Gone once the table moves on.
  var refusal: String? { get }
  /// What only the host may do; `nil` for guests.
  var hosting: (any CardTableHosting)? { get }

  func send(_ action: SeatAction)
  /// Without an open screen the others don't wait for this phone.
  func screenDidChange(isOpen: Bool)
  /// The screen has shown everything up to `view`. The table goes on once all phones have.
  func screenDidShow(_ view: SeatView)
}

/// Keeps the table going when someone can't.
@MainActor
protocol CardTableHosting: AnyObject {
  /// Lets the computer play for someone whose phone is gone, until it is back.
  func setStandIn(for seat: UUID, _ isPlaying: Bool)
}

extension CardTablePlaying {
  var view: SeatView { snapshot.view }
}

/// How far the table screen of this phone is.
struct ScreenProgress {
  var isOpen = false {
    didSet { if !isOpen { shown = nil } }
  }
  var shown: SeatView?

  func hasShown(_ view: SeatView) -> Bool { !isOpen || shown == view }
}
