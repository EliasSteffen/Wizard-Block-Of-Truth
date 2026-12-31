import SwiftUI
import WizardDomain

/// The trump mark with the symbol its suit has on the cards.
struct SuitMark: View {
  let trump: Trump
  let size: CGFloat

  var body: some View {
    TrumpMark(trump: trump, size: size)
      .overlay {
        if let suit = trump.suit {
          Image(systemName: suit.symbolName)
            .font(.system(size: size * 0.42))
            .foregroundStyle(WizardColor.avatarInk)
        }
      }
  }
}
