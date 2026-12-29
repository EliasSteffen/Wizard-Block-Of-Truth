import SwiftUI

extension View {
  /// Checks the App Store for a newer version on appear and whenever the scene becomes active (throttled by
  /// `AppUpdateChecker`), and offers it on a dismissible sheet with the release notes.
  @MainActor
  func appUpdateCheck() -> some View {
    modifier(AppUpdateCheckModifier())
  }
}

private struct AppUpdateCheckModifier: ViewModifier {
  @StateObject private var checker = AppUpdateChecker()
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  func body(content: Content) -> some View {
    content
      .task {
        await checker.checkIfNeeded()
      }
      .onChange(of: scenePhase) { _, newPhase in
        guard newPhase == .active else { return }
        Task { await checker.checkIfNeeded() }
      }
      .sheet(
        item: Binding(
          get: { checker.availableUpdate },
          set: { update in if update == nil { checker.dismissUpdate() } }
        )
      ) { update in
        AppUpdateSheet(
          update: update,
          onUpdate: {
            openURL(update.storeURL)
            checker.dismissUpdate()
          },
          onSkip: { checker.skipVersion(of: update) },
          onLater: { checker.dismissUpdate() }
        )
      }
  }
}

/// "Update available" with what is new in it. Swiping it away means "Later".
private struct AppUpdateSheet: View {
  let update: AvailableAppUpdate
  let onUpdate: () -> Void
  let onSkip: () -> Void
  let onLater: () -> Void

  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(
            verbatim: AppText.format(
              "UI.UpdateCheck.Message",
              fallback: "Version %@ of Wizard Block of Truth is available in the App Store.",
              update.version
            )
          )
          .font(.subheadline)
          .foregroundStyle(WizardColor.muted)
          .fixedSize(horizontal: false, vertical: true)
          if !update.releaseNoteLines.isEmpty {
            releaseNotes
          }
        }
        .padding(20)
      }
      .scrollBounceBehavior(.basedOnSize)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        actions
      }
      .wizardBackground()
      .navigationTitle("UI.UpdateCheck.Title")
      .inlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("UI.UpdateCheck.Later", action: onLater)
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var releaseNotes: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(update.releaseNoteLines.enumerated()), id: \.offset) { _, line in
        if line.isBullet {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "•")
              .foregroundStyle(WizardColor.accent)
              .accessibilityHidden(true)
            Text(verbatim: line.text)
              .fixedSize(horizontal: false, vertical: true)
          }
          .font(.subheadline)
        } else {
          Text(verbatim: line.text)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .foregroundStyle(WizardColor.text)
    .wizardCard()
  }

  private var actions: some View {
    VStack(spacing: 4) {
      Button("UI.UpdateCheck.Update", action: onUpdate)
        .buttonStyle(.wizardPrimary)
      Button("UI.UpdateCheck.Skip", action: onSkip)
        .buttonStyle(.plain)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .frame(minHeight: 44)
    }
    .padding(.horizontal, 20)
    .padding(.top, 12)
    .background(WizardColor.background)
  }
}
