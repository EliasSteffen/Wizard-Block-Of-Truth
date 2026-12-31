import Foundation
import Observation
import WizardCardPlay
import WizardNet

/// The table on a guest's phone. Shows what the host sends and asks the host for every move. `MultiplayerGameStore`
/// owns the session's callbacks and passes on what concerns the table.
@MainActor
@Observable
final class GuestCardTableStore: CardTablePlaying {
  private(set) var snapshot: TableSnapshot
  private(set) var refusal: String?
  private var isConnected: Bool
  private var pendingMove: UUID?

  @ObservationIgnored private let session: GuestSessionService
  @ObservationIgnored private var progress = ScreenProgress()

  init(session: GuestSessionService, snapshot: TableSnapshot) {
    self.session = session
    self.snapshot = snapshot
    self.isConnected = session.connectionState == .connected
    confirmShown()
  }

  var isReady: Bool { isConnected && pendingMove == nil }
  var hosting: (any CardTableHosting)? { nil }

  func send(_ action: SeatAction) {
    guard isReady else { return }
    do {
      pendingMove = try session.submit(.action(action, at: snapshot.view.moment))
      refusal = nil
    } catch {
      refusal = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    }
  }

  func screenDidChange(isOpen: Bool) {
    progress.isOpen = isOpen
    confirmShown()
  }

  func screenDidShow(_ view: SeatView) {
    progress.shown = view
    confirmShown()
  }

  private func confirmShown() {
    if progress.hasShown(snapshot.view) { session.confirmTableShown() }
  }

  // MARK: - Session

  func receive(_ snapshot: TableSnapshot) {
    self.snapshot = snapshot
    refusal = nil
    confirmShown()
  }

  func moveDidFinish(_ id: UUID, outcome: GuestCommandOutcome) {
    guard id == pendingMove else { return }
    pendingMove = nil
    refusal = GuestCommandFeedback.message(for: outcome)
  }

  func connectionDidChange() {
    isConnected = session.connectionState == .connected
  }
}
