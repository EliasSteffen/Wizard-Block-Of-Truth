import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import WizardDomain

/// Colors of the app: violet glass, cyan and magenta runes and one amber core, like the cube in the app icon.
enum WizardColor {
  static let background = adaptive(light: 0xF2EEF9, dark: 0x140D22)
  static let card = adaptive(light: 0xFFFFFF, dark: 0x1F1633)
  /// Fields, keys and selected rows on a card.
  static let raised = adaptive(light: 0xE6DEF3, dark: 0x2B1F45)
  static let line = adaptive(light: 0xCFC3E4, dark: 0x43345F)
  static let text = adaptive(light: 0x1D1230, dark: 0xF4F0FF)
  static let muted = adaptive(light: 0x5F5279, dark: 0xB5A8D0)
  /// Actions and selections. Also `AccentColor` in the asset catalog.
  static let accent = adaptive(light: 0x006E78, dark: 0x4FE3E6)
  /// Text on `accent` and `amber`.
  static let onAccent = adaptive(light: 0xFFFFFF, dark: 0x0E1726)
  /// Special cards and hints about the rules.
  static let magenta = adaptive(light: 0xA3158F, dark: 0xF06BE0)
  /// The leader and finished rounds.
  static let amber = adaptive(light: 0x8A4E00, dark: 0xFFB64A)
  /// Lost points, forbidden numbers and warnings.
  static let ember = adaptive(light: 0xA83210, dark: 0xFF8C6B)
  /// Pictures on a player's hexagon and everything printed on a suit's playing card.
  static let avatarInk = Color(hex: 0x140D22)
  /// Behind `avatarInk`: marks who begins.
  static let beginner = Color(hex: 0xFFB64A)
  /// Playing cards without a suit, from top to bottom. Like the suits the same in light and dark.
  static let specialCard = [Color(hex: 0x5B3AA8), Color(hex: 0x33205F)]
  static let specialCardInk = Color(hex: 0xF4F0FF)
  static let cardBack = Color(hex: 0x0F4C5A)
  static let cardBackLine = Color(hex: 0x4FE3E6)
  static let cardBackMark = Color(hex: 0xFFB64A)

  /// The card table, from the far end to the near one.
  static let tableTop = [adaptive(light: 0xDCD0F0, dark: 0x2A1C48), adaptive(light: 0xCDBEEA, dark: 0x3F2D68)]
  static let tableFrame = [adaptive(light: 0xB7A3DE, dark: 0x4A3575), adaptive(light: 0xA48DD3, dark: 0x6A4FA3)]
  static let tableEdge = adaptive(light: 0x7D67AB, dark: 0x2A1C48)

  static func player(_ color: PlayerColor) -> Color {
    switch color {
    case .cyan:
      return Color(hex: 0x4FE3E6)
    case .magenta:
      return Color(hex: 0xF06BE0)
    case .amber:
      return Color(hex: 0xFFB64A)
    case .violet:
      return Color(hex: 0xA896FF)
    case .green:
      return Color(hex: 0x7BE38B)
    case .ember:
      return Color(hex: 0xFF8C6B)
    }
  }

  /// The suits of the cards; `nil` without a trump.
  static func trump(_ trump: Trump) -> Color? {
    switch trump {
    case .red:
      return Color(hex: 0xE5484D)
    case .yellow:
      return Color(hex: 0xF2B91D)
    case .green:
      return Color(hex: 0x3FAE62)
    case .blue:
      return Color(hex: 0x4A86F7)
    case .noTrump:
      return nil
    }
  }

  private static func adaptive(light: UInt32, dark: UInt32) -> Color {
#if canImport(UIKit)
    Color(uiColor: UIColor { traits in
      UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
    })
#else
    Color(nsColor: NSColor(name: nil) { appearance in
      NSColor(Color(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
    })
#endif
  }
}

extension Color {
  /// `0xRRGGBB` in sRGB.
  fileprivate init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}

/// Grenze Gotisch for titles and scores; everything else, names included, uses the system font.
enum WizardFont {
  static let displayName = "GrenzeGotischLining-SemiBold"

  /// Scales with the text size setting.
  static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title3) -> Font {
    .custom(displayName, size: size, relativeTo: style)
  }

  /// For letters inside a picture, which doesn't grow with the text size.
  static func fixedDisplay(_ size: CGFloat) -> Font {
    .custom(displayName, fixedSize: size)
  }

  static let hero = display(38, relativeTo: .largeTitle)
  static let title = display(28, relativeTo: .title)
  static let section = display(22, relativeTo: .title3)
  static let score = display(26, relativeTo: .title2)

  /// Navigation titles in the display font. Call once at launch.
  @MainActor
  static func applyToNavigationBars() {
#if canImport(UIKit)
    guard let large = UIFont(name: displayName, size: 38), let inline = UIFont(name: displayName, size: 22) else {
      return
    }
    let color = UIColor(WizardColor.text)
    let bar = UINavigationBar.appearance()
    bar.largeTitleTextAttributes = [
      .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large, maximumPointSize: 52),
      .foregroundColor: color,
    ]
    bar.titleTextAttributes = [
      .font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline, maximumPointSize: 28),
      .foregroundColor: color,
    ]
#endif
  }
}

extension View {
  /// Background of every screen.
  func wizardBackground() -> some View {
    background(WizardColor.background.ignoresSafeArea())
  }

  /// A `Form` or `List` on the app's background. Its rows need `wizardRow()`.
  func wizardForm() -> some View {
    scrollContentBackground(.hidden)
      .wizardBackground()
  }

  /// Rows of a `wizardForm()` (apply it to sections or groups of rows).
  func wizardRow() -> some View {
    listRowBackground(WizardColor.card)
      .listRowSeparatorTint(WizardColor.line)
  }

  func wizardCard(padding: CGFloat = 16, fill: Color = WizardColor.card) -> some View {
    self.padding(padding)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  @ViewBuilder
  func inlineNavigationTitle() -> some View {
#if os(iOS)
    navigationBarTitleDisplayMode(.inline)
#else
    self
#endif
  }
}
