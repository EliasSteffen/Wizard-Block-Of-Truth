---
name: wizard-ui-localization
description: >-
  Guides SwiftUI UI work and localization for Wizard Block of Truth: views under
  WizardApp/UI, GameStore patterns, Localizable.xcstrings keys, AppLocalization,
  and user-facing errors. Use when adding screens, Text labels, settings, theming,
  or translating strings.
disable-model-invocation: true
---

# Wizard UI and Localization

## UI code location

- Views: `Sources/WizardApp/UI/`
- App entry: `Sources/WizardApp/WizardApp.swift` — root `RootView` (tabs: games, players, rulebook), `MultiplayerCoordinator` environment, SwiftData container
- `RootView` also provides the player profiles (`\.profileDirectory`) and `GameArchive` (all stored games, decoded once)

## Look

Everything visual comes from `UI/Theme/`; do not use system materials, `Color.secondary` or stock button styles on the app's screens.

- Colors: `WizardColor` (light and dark). Fonts: `WizardFont` (Grenze Gotisch for titles and numbers, system font for text).
- Surfaces: `.wizardBackground()`, `.wizardCard()`, and `.wizardForm()` + `.wizardRow()` for `Form`s.
- Controls: `.wizardPrimary` / `.wizardCompact` button styles, `NumberGrid`, `WizardStepper`, `WizardSegments`, `WizardNote`, `WizardEmptyState`, `SectionTitle`.
- Art: `Glyph(name)` (template icons) and `Illustration(name:)`; people via `PlayerBadge` / `PlayerAvatarView`.
- The crystal ball (`OrbForecastViews`) stays quiet: one muted line at the bottom, a sheet on tap, no color or motion of its own.

Follow existing view structure (sheets, navigation, environment objects) in neighboring files before introducing new patterns.

## State and stores

- **`GameStore`** (`@MainActor`, `ObservableObject`) — single-phone games; loads/saves via SwiftData `GameSnapshotEntity`, applies `GameCommand`.
- **`MultiplayerGameStore`** — guest or host-attached multiplayer session view of `currentGame`.
- Prefer **`GameStoring`** protocol when injecting stores for tests.

Surface errors via `lastError` / `AppErrorMessage`; do not swallow domain failures silently.

## Theming and language

- Color scheme: `@AppStorage("app.colorScheme")` + `AppColorScheme` → `preferredColorScheme`
- Language: `@AppStorage("app.language")` + `AppLanguage` → `environment(\.locale, ...)`
- Language changes apply immediately (no app restart).

## Localization

Full baseline: [localization.md](../../../localization.md) (repo root).

| Topic | Rule |
|-------|------|
| Catalog | `Wizard-Block-Of-Truth/Localizable.xcstrings` |
| Dev language | English (`en`); also maintain **German (`de`)** for every real key |
| Key format | Dot-separated namespaces: `settings.appearance.title`, `error.domain.invalidPlayerCount` |
| Static UI | `Text("key")` |
| Dynamic | `AppText.string/format/list` with an English fallback; the view reads `@Environment(\.locale)` so it follows a language change |
| NSError | `AppLocalization.format(_:languageCode:fallback:)` |
| Wording | en: bet, won tricks, dealer, hand size. de: Ansage, Stiche, Geber, Handgrösse ("ss", never "ß") |
| Format args | One key with placeholders—no string concatenation |

`DomainError` already uses localized keys in `Errors.swift`. App-layer errors should use `AppErrorMessage` / catalog keys, not hardcoded English in production paths.

## After adding or changing keys

`Tests/WizardAppTests/LocalizationCatalogTests.swift` verifies:

- Catalog file exists
- Non-empty entries have **en** and **de**
- Placeholder consistency across locales
- Keys referenced from source exist in the catalog

Run `swift test --filter LocalizationCatalogTests` after string changes.

## Multiplayer UI

Host lobby / join flows: `MultiplayerLobbyView`, `JoinGameView`, `GuestWaitingView`, `GuestGameSessionView`. Respect host vs guest capabilities from `wizard-multiplayer`—disable or hide controls guests must not use.

Guest flow: `JoinGameView` (tap-to-join list of hosts on the same Wi-Fi, seat picker validated with `SeatNameRules`,
"Rejoin" from `SavedGuestSession`) → `GuestWaitingView` (live lobby) → `GuestGameSessionView` (bet / won-tricks entry via
`NumberGrid`; the own bet stays editable until all bets are in, the own won tricks until the
host finalizes — decided client-side by `GuestEntryPhaseResolver`, which mirrors `CommandAuthorizer`). Shared chrome
(connection banner, leave controls, Bomb/Cloud indicator) lives in `GuestSessionChrome.swift`, pure logic in
`GuestSessionPresentation.swift` (tests: `GuestSessionPresentationTests`). The game list shows live sessions at the top and
a "Guest copy" badge on read-only finished guest games.

## Players and profiles

- `ProfileLibrary` writes profiles (`PlayerProfileEntity`) and keeps stored games in step (rename, delete, link past games); `ProfileDirectory` is the read-only value the views get.
- `TableDraft` + `NewGameView` seat profiles, guests (name only) and, for several phones, open seats. Games with cards in
  the app begin with "Who are you?" (`wizard-card-play`).
  `SeatTableView` shows them: tap for actions, touch and hold to drag (`SeatGridLayout` maps points to seats).
- `PlayersView` / `PlayerProfileView` show `PlayerStatistics` from `GameArchive`.

## Entering a round

`GameSessionView` → `ValueEntryView` (logic in `ValueEntryFlow`) for open bets and won tricks, `SealedBetsView` for hidden and secret bets, `CloudCardView` for the Cloud, `RoundEditorView` to correct a finished round, `TableOrderView` to change dealer and seats while playing (`SeatTableView` with `.runningGame`), `TrumpView` to note the trump (tap "Trump" in the header; optional, never ask for it), `GameOverView` at the end. Saving won tricks that complete the round also finalizes it (`ValueEntryFlow.commandsToSave`); "Finish the round" is only left for the multi-phone host when a guest's phone sent the last value. The scoreboard shows won tricks only once there are some (`Round.showsWonTricks`). Never show a bet while `game.areBetsRevealed(inRoundAt:)` is false.

## Persistence

Game JSON stored on `GameSnapshotEntity` via `GameCodec`. UI should call store methods (`createGame`, `apply`, `replaceCurrentGame`) rather than writing entities directly.
