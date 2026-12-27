import SwiftUI

/// About the app, inside Settings.
struct AboutInfoView: View {
  @Environment(\.locale) private var locale

  private static let wizardWikipediaURL = URL(string: "https://en.wikipedia.org/wiki/Wizard_(card_game)")!
  private static let releaseNotesURL = URL(
    string: "https://eliassteffen.github.io/Wizard-Block-Of-Truth/release-notes/"
  )!

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Illustration(name: "scene.cube", width: 140, height: 140)
          .frame(maxWidth: .infinity)
        Text("UI.Info.Body")
          .font(.body)
          .foregroundStyle(WizardColor.text)
          .fixedSize(horizontal: false, vertical: true)
          .wizardCard()
        VStack(alignment: .leading, spacing: 0) {
          Link(destination: Self.wizardWikipediaURL) {
            Text("UI.Info.LinkTitle").linkRow()
          }
          Link(destination: Self.releaseNotesURL) {
            Text("UI.Info.ReleaseNotes.LinkTitle").linkRow()
          }
        }
        .wizardCard(padding: 14)
        Text("UI.Info.Attribution")
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
      }
      .padding(16)
    }
    .wizardBackground()
    .navigationTitle("UI.Info.Title")
    .inlineNavigationTitle()
  }
}
