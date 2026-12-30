import SwiftUI
import WizardDomain
import WizardNet

/// Guest after claiming a seat, until the host starts the game (`GameSessionContainerView` then switches to
/// `GuestGameSessionView`). Shows the live lobby, the connection state and lets the guest leave.
struct GuestWaitingView: View {
  @ObservedObject var store: MultiplayerGameStore

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.profileDirectory) private var profiles

  private var guestPlayerID: UUID? {
    if case .guest(let playerId) = store.role { return playerId }
    return nil
  }

  private var isLive: Bool {
    !store.connectionState.isEnded
  }

  private var seats: [GuestWaitingSeat] {
    GuestWaitingSeat.make(
      slots: store.lobbySlots,
      players: store.currentGame?.players ?? [],
      guestPlayerID: guestPlayerID
    )
  }

  private var ownName: String? {
    guard let guestPlayerID else { return nil }
    return seats.first(where: { $0.id == guestPlayerID })?.name
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        GuestConnectionBannerView(store: store, onClose: { dismiss() })

        if isLive {
          status
        }

        seatList
      }
      .padding(16)
    }
    .wizardBackground()
    .navigationTitle(
      store.currentGame?.name ?? AppText.string("UI.GameSession.NavigationFallback", fallback: "Game")
    )
    .inlineNavigationTitle()
    .guestSessionLeaveControls(store: store)
    .keepsScreenAwake(isLive)
  }

  private var status: some View {
    VStack(spacing: 8) {
      Illustration(name: "scene.join", width: 240, height: 155)
      Text("UI.GuestWaiting.Message")
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
      if let ownName {
        Text(verbatim: AppText.format("UI.GuestWaiting.PlayingAs", fallback: "You play as %@.", ownName))
          .font(.subheadline)
          .foregroundStyle(WizardColor.muted)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
  }

  private var seatList: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("UI.GuestWaiting.Players.Header")
      ForEach(seats) { seat in
        seatRow(seat)
      }
      Text("UI.GuestWaiting.SeatOrder.Footer")
        .font(.footnote)
        .foregroundStyle(WizardColor.muted)
    }
  }

  private func seatRow(_ seat: GuestWaitingSeat) -> some View {
    HStack(spacing: 12) {
      PlayerAvatarView(appearance: appearance(of: seat), name: seat.name, size: 40)
      Text(verbatim: seat.name)
        .font(.headline)
        .foregroundStyle(WizardColor.text)
        .lineLimit(1)
      Spacer(minLength: 8)
      seatBadge(seat)
        .font(.footnote)
    }
    .wizardCard(padding: 12, fill: seat.isYou ? WizardColor.raised : WizardColor.card)
    .accessibilityElement(children: .combine)
  }

  /// The guest's own profiles where a name matches, else the color of the seat.
  private func appearance(of seat: GuestWaitingSeat) -> PlayerAppearance {
    profiles.profiles.first { ProfileLinking.isSameName($0.name, seat.name) }?.appearance
      ?? .guest(seatIndex: seat.number - 1)
  }

  @ViewBuilder
  private func seatBadge(_ seat: GuestWaitingSeat) -> some View {
    if seat.isYou {
      Text("UI.GuestWaiting.You")
        .fontWeight(.semibold)
        .foregroundStyle(WizardColor.accent)
    } else if seat.isHost {
      Text("UI.GuestWaiting.Seat.Host")
        .foregroundStyle(WizardColor.amber)
    } else {
      switch seat.device {
      case .connected:
        Label("UI.GuestWaiting.Seat.Phone", systemImage: "iphone")
          .foregroundStyle(WizardColor.muted)
      case .offline:
        Label("UI.GuestWaiting.Seat.Offline", systemImage: "iphone.slash")
          .foregroundStyle(WizardColor.ember)
      case .noPhone:
        Text(
          store.currentGame?.mode == .cardPlay
            ? "UI.JoinGame.Seat.Status.Open"
            : "UI.GuestWaiting.Seat.HostEnters"
        )
        .foregroundStyle(WizardColor.muted)
      case .computer:
        Label("UI.CardTable.Seat.Computer", systemImage: "cpu")
          .foregroundStyle(WizardColor.muted)
      }
    }
  }
}
