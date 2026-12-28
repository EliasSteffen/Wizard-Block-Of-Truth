# Wizard Project — Reference

## Directory map (key paths)

```
Sources/WizardDomain/
  Game/Game.swift          — Game aggregate, apply(command)
  Game/Commands.swift     — GameCommand enum + apply(to:)
  Models/Models.swift       — Player, Round, RoundEntry, GameMode
  Models/Card.swift         — Special cards
  Rules/Constraints.swift   — GameConstraint, RoundConstraint
  Rules/GameRules.swift     — GameRules, presets; GameLength.swift, SpecialCard.swift
  Statistics/               — Standings, player statistics, forecasts (derived, never stored)
  Rules/Rules.swift         — Validation helpers
  Support/Errors.swift      — DomainError

Sources/WizardNet/
  WireProtocol.swift        — WireEnvelope, WirePayload
  HostSessionService.swift  — Host session + snapshots
  GuestSessionService.swift — Guest client
  CommandAuthorizer.swift   — Guest command allow-list
  TCPNetworkTransport.swift — TCP + Bonjour
  FrameCodec.swift          — Framing over TCP

Sources/WizardApp/
  WizardApp.swift           — @main, model container, coordinator env
  App/GameStore.swift       — Single-phone persistence + commands
  App/GameCodec.swift       — Game JSON encode/decode for SwiftData
  App/GameArchive.swift     — All stored games decoded once (list, statistics, forecasts)
  Profiles/                 — Player profiles: library, directory, linking, table draft
  Multiplayer/              — Coordinator, MultiplayerGameStore, lobby
  UI/                       — SwiftUI views (RootView: three tabs)
  UI/Theme/                 — Colors, fonts, shapes, controls, avatars
  Persistence/              — GameSnapshotEntity, PlayerProfileEntity

Wizard-Block-Of-Truth/
  Localizable.xcstrings     — String catalog (en + de)
  Assets.xcassets           — Avatars, Glyphs, Illustrations (own art, vector SVG)
  Fonts/                    — Grenze Gotisch (OFL), subset with lining figures
  Info.plist

Tests/
  WizardDomainTests/
  WizardNetTests/
  WizardAppTests/
```

## Out of scope unless asked

| Path | Purpose |
|------|---------|
| `site/` | Astro marketing / support / privacy site (builds to GitHub Pages) |
| `.github/workflows/`, `app-release.json` | Release pipeline: short workflows that call the shared repo App-Store-App-Release-Template. Branches `develop` (next version, TestFlight on every push) and `release` (live; a pull request to it submits to Apple). README → Release pipeline |
| `version.json`, `release-notes.json` | App version (set by the pipeline) and release notes for App Store and website |
| `fastlane/` | App Store texts per locale; only locale folders may be in `fastlane/metadata`. `release_notes.txt` is generated from `release-notes.json` |
| `Assets/icon.png` | App icon source asset |

## Docs in repo

- `localization.md` — string catalog rules and key naming
- `todos.md` — roadmap (multi-phone flow, planned features)
