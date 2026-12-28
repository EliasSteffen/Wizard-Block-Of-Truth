import SwiftUI
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Someone moved to another chair, or the wrong person was set to deal: changes the table of a running game from the
/// open round on.
struct TableOrderView: View {
  let game: Game
  /// Saves the new table; an error stays on this screen.
  let onSave: ([GameCommand]) -> Error?

  @State private var table: TableDraft
  @State private var errorText: String?

  @Environment(\.dismiss) private var dismiss

  init(game: Game, onSave: @escaping ([GameCommand]) -> Error?) {
    self.game = game
    self.onSave = onSave
    _table = State(initialValue: TableDraft(running: game))
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          SeatTableView(table: $table, purpose: .runningGame)
            .wizardCard(padding: 14)
          Text("UI.TableOrder.Hint")
            .font(.footnote)
            .foregroundStyle(WizardColor.muted)
            .fixedSize(horizontal: false, vertical: true)
          if let errorText {
            WizardNote(text: errorText, tint: WizardColor.ember)
          }
        }
        .padding(20)
      }
      .scrollBounceBehavior(.basedOnSize)
      .wizardBackground()
      .navigationTitle("UI.TableOrder.Title")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.Common.Cancel") { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(action: save) {
          Label { Text("UI.TableOrder.Save") } icon: { Glyph("seal") }
        }
        .buttonStyle(.wizardPrimary)
        .disabled(table.arrangeCommand(for: game) == nil)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(WizardColor.background)
      }
    }
    .onChange(of: table) { _, _ in errorText = nil }
  }

  private func save() {
    if let command = table.arrangeCommand(for: game), let error = onSave([command]) {
      errorText = AppErrorMessage.presentableMessage(for: error, languageCode: AppLanguage.catalogLookupLanguageCode)
    } else {
      dismiss()
    }
  }
}
