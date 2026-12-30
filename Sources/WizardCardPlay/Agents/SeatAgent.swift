/// Plays a seat. Gets exactly what a person in that seat would see, so it can't cheat.
public protocol SeatAgent: Sendable {
  /// `nil` when it is not this seat's turn.
  func action(for view: SeatView) -> SeatAction?
}
