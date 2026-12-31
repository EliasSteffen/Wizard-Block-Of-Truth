import Foundation
import Observation
import WizardCardPlay
import WizardDomain
import WizardNet

/// The table on the phone that hosts the game: plays the host's seat, keeps the table going (`SeatAutopilot`) and stores
/// the cards after every move.
@MainActor
@Observable
final class HostCardTableStore: CardTablePlaying, CardTableHosting {
  private(set) var snapshot: TableSnapshot
  private(set) var refusal: String?
  private(set) var isReady: Bool

  @ObservationIgnored private let session: HostSessionService
  @ObservationIgnored private let authority: CardTableAuthority
  @ObservationIgnored private let storage: CardTableStorage
  @ObservationIgnored private let autopilot: SeatAutopilot
  @ObservationIgnored private var stored: CardTableStorage.Record?
  @ObservationIgnored private var progress = ScreenProgress()

  init(
    session: HostSessionService,
    authority: CardTableAuthority,
    storage: CardTableStorage,
    pace: SeatAutopilot.Pace = .comfortable
  ) {
    self.session = session
    self.authority = authority
    self.storage = storage
    self.autopilot = SeatAutopilot(session: session, authority: authority, pace: pace)
    self.snapshot = Self.snapshot(of: authority, seat: session.hostReservedPlayerId)
    self.isReady = session.isActive
    session.onTableShown = { [weak autopilot] in autopilot?.tableDidChange() }
  }

  var hosting: (any CardTableHosting)? { self }

  /// Nobody else can join, so there is no connection to keep.
  var isSolo: Bool { authority.isSolo }

  func send(_ action: SeatAction) {
    let code = session.submit(.action(action, at: snapshot.view.moment), from: snapshot.view.seat)
    refusal = code.map { MultiplayerReasonText.message(for: $0, languageCode: AppLanguage.catalogLookupLanguageCode) }
  }

  func screenDidChange(isOpen: Bool) {
    progress.isOpen = isOpen
    confirmShown()
  }

  func screenDidShow(_ view: SeatView) {
    progress.shown = view
    confirmShown()
  }

  func setStandIn(for seat: UUID, _ isPlaying: Bool) {
    session.setStandIn(for: seat, isPlaying)
  }

  private func confirmShown() {
    guard let seat = session.hostReservedPlayerId, progress.hasShown(snapshot.view) else { return }
    session.seatDidShowTable(seat, revision: session.revision)
  }

  // MARK: - Session

  /// After every move and whenever someone comes or goes.
  func sessionDidChange() {
    save()
    isReady = session.isActive
    let next = Self.snapshot(of: authority, seat: session.hostReservedPlayerId)
    if next != snapshot {
      snapshot = next
      refusal = nil
    }
    confirmShown()
    autopilot.tableDidChange()
  }

  func sessionDidEnd() {
    autopilot.stop()
    isReady = false
    if authority.game.isFinished {
      storage.delete(gameID: authority.game.id)
    }
  }

  private func save() {
    let record = CardTableStorage.Record(deal: authority.table.deal, hostSeat: session.hostReservedPlayerId)
    guard record != stored else { return }
    storage.save(record, gameID: authority.game.id)
    stored = record
  }

  private static func snapshot(of authority: CardTableAuthority, seat: UUID?) -> TableSnapshot {
    authority.tableSnapshot(for: seat ?? authority.game.players[0].id)
  }
}
