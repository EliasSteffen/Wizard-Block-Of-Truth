import SwiftUI
import WizardDomain

/// A player's hexagon: picture of the profile, or the initial of a guest. Decorative, the name is always next to it.
struct PlayerAvatarView: View {
  let appearance: PlayerAppearance
  let name: String
  var size: CGFloat = 44

  var body: some View {
    ZStack {
      HexagonShape()
        .fill(WizardColor.player(appearance.color))
      if let avatar = appearance.avatar {
        Image(avatar.assetName)
          .renderingMode(.template)
          .resizable()
          .scaledToFit()
          .frame(width: size * 0.62, height: size * 0.62)
      } else {
        Text(verbatim: initial)
          .font(WizardFont.fixedDisplay(size * 0.54))
      }
    }
    .foregroundStyle(WizardColor.avatarInk)
    .frame(width: size, height: size * 1.12)
    .accessibilityHidden(true)
  }

  private var initial: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "?"
  }
}

/// Avatar of someone at a table, with the marks for leader, dealer and computer players.
struct PlayerBadge: View {
  let player: Player
  let players: [Player]
  /// What stands next to it, if that isn't the player's name.
  var name: String?
  var size: CGFloat = 44
  var isLeader = false
  var isDealer = false

  @Environment(\.profileDirectory) private var profiles

  var body: some View {
    PlayerAvatarView(
      appearance: profiles.appearance(of: player, among: players),
      name: name ?? player.name,
      size: size
    )
    .overlay(alignment: .top) {
      if isLeader {
        mark("glyph.crown", color: WizardColor.amber)
          .offset(y: -size * 0.27)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if isDealer {
        mark("glyph.dealer", color: WizardColor.text)
          .offset(x: size * 0.14, y: size * 0.08)
      }
    }
    .overlay(alignment: .bottomLeading) {
      if player.isComputer {
        Image(systemName: "cpu.fill")
          .font(.system(size: size * 0.36, weight: .bold))
          .foregroundStyle(WizardColor.text)
          .offset(x: -size * 0.1, y: size * 0.04)
          .accessibilityHidden(true)
      }
    }
  }

  private func mark(_ name: String, color: Color) -> some View {
    Image(name)
      .renderingMode(.template)
      .resizable()
      .scaledToFit()
      .frame(width: size * 0.48, height: size * 0.48)
      .foregroundStyle(color)
      .accessibilityHidden(true)
  }
}
