<!-- Header Section -->
<div align="center">

# 🃏 Wizard Block of Truth

![Swift](https://img.shields.io/badge/Swift-5-orange?style=for-the-badge&logo=swift&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-iOS%2018%2B-blue?style=for-the-badge&logo=apple&logoColor=white)
![App Store](https://img.shields.io/badge/App%20Store-Available-green?style=for-the-badge&logo=app-store&logoColor=white)

<br/>

### [📲 Download on the App Store](https://apps.apple.com/app/id6761933762) · [🌐 Website](https://eliassteffen.github.io/Wizard-Block-Of-Truth/)

<br/>

The modern score sheet for Wizard nights. Replace paper chaos with a fast, transparent game flow: bids, tricks, scoring, round history, and local multiplayer in one clean app.

</div>

---

## ✨ Features

- **🃏 Track every trick** — Every game is saved on device with searchable history, timestamps, and quick resume.
- **🎴 Cards in the app** — Play without a deck: everyone holds their hand on their own iPhone, the app deals, checks the rules and keeps the score. Special cards included.
- **🤖 Against the computer** — Practice alone or give open seats to computer players.
- **⚡ Set up in seconds** — Tap the profiles of 2–6 players in seating order, pick one phone or several, and choose a rule set before the first deal.
- **📜 Your rules** — Classic, tournament, anniversary or Maximus, plus single rules: ±1 or Canadian rule, secret bets, foresight, length, and the nine special cards.
- **🧙 Player profiles** — Avatars and statistics across all games: hit rate, wins, streaks, best hand size, head-to-head.
- **🔮 The crystal ball** — Learns from all your games and quietly guesses who bets what, who misses, and how the game ends.
- **📊 Live scores, zero math** — Bids, tricks, round totals, and per-player trends on a scoreboard that updates as you play.
- **🛡 Keep every round honest** — Validation catches impossible totals early, like when the sum of bids must not equal the hand size.
- **📶 LAN multiplayer** — One device per player on the same Wi-Fi, with the host staying authoritative.

---

## 📱 Screenshots

| Game list | Create game | Scoreboard | Enter bids |
| :---: | :---: | :---: | :---: |
| ![Game list](screenshots/game-list.png) | ![Create game](screenshots/create-game.png) | ![Scoreboard](screenshots/scoreboard.png) | ![Enter bids](screenshots/enter-bets.png) |

---

## 🕹️ How it works

1. **Create a game** — Seat the players, pick the first dealer and the rules. Choose several phones when everyone has their own iPhone, or cards in the app when you have no deck.
2. **Enter bids and tricks** — Step through each round with guided entry, and note the trump if you like. Dealer and seating order can change at any time. The app validates sums and keeps the host authoritative in multiplayer.
3. **Review and continue** — Inspect round history, spot corrections, and pick up saved games whenever you return to the table.

---

## 🛠️ Development

### Prerequisites

| Software | Version |
| :--- | :--- |
| **Xcode** | 16+ |
| **iOS** | 18.0+ |

### Getting started

1. **Clone the repository**
   ```bash
   git clone https://github.com/EliasSteffen/Wizard-Block-Of-Truth.git
   ```

2. Open `Wizard-Block-Of-Truth.xcodeproj` in **Xcode** and run.

### Project structure

```
Sources/            App source code (Swift)
Tests/              Unit tests
Assets/             App assets
app-release.json    Settings for the release pipeline
version.json        App version
release-notes.json  Release notes for the App Store and the website
fastlane/           App Store texts and screenshots per locale
screenshots/        Screenshots for this README
site/               Marketing website (Astro, GitHub Pages)
```

---

## 🚀 Release pipeline

Build, TestFlight, submission to Apple, versions and tags come from the shared pipeline [App-Store-App-Release-Template](https://github.com/EliasSteffen/App-Store-App-Release-Template) (documented there, in German). This repo only contains short workflows that call it and [`app-release.json`](app-release.json) with the settings of this app.

| Branch | What |
| :--- | :--- |
| `develop` | default branch, the next version. Every push goes to TestFlight. |
| `release` | exactly what is live: App Store and website. Changes only through a pull request that Apple has approved. |
| `hotfix/*` | created from `release` for a fix that cannot wait; also goes to TestFlight on every push. |

### Shipping a new version

1. **Merge to `develop`.** The first push after a release sets the next minor version in `version.json` (1.2.0 → 1.3.0, on `hotfix/*` 1.2.1). Set a major version there by hand; the automation never lowers it.
2. **Write the release notes:** a new entry at the top of [`release-notes.json`](release-notes.json) with `version`, `date`, and `title` and `highlights` in German and English. The App Store and the website both use it. Update [`review_notes.txt`](fastlane/review_notes.txt) for Apple's review too.
3. **Open a pull request `develop` → `release`.** ⚠️ This submits the version to Apple. A draft submits nothing until it is marked ready.
4. **Wait.** The check *Apple-Prüfung* shows the state. After the approval the pull request is merged, the website deployed, the version released in the App Store and tagged. After a rejection there is a comment; a new commit submits again.
5. After a **hotfix**, merge `release` into `develop`.

### Workflows

| Workflow | What |
| :--- | :--- |
| [`version.yml`](.github/workflows/version.yml) | sets the next version and starts the TestFlight build |
| [`ios.yml`](.github/workflows/ios.yml) | Simulator build for pull requests; tests and TestFlight upload for `develop` and `hotfix/*` |
| [`test.yml`](.github/workflows/test.yml) | `swift test` for pull requests |
| [`release-gate.yml`](.github/workflows/release-gate.yml) | store texts are complete and exactly this code is in TestFlight |
| [`app-store.yml`](.github/workflows/app-store.yml), [`app-review-poll.yml`](.github/workflows/app-review-poll.yml) | submit to Apple, then ask hourly for the result |
| [`release.yml`](.github/workflows/release.yml) | after the merge: website ([`pages.yml`](.github/workflows/pages.yml)), tag and GitHub release |
| [`store-promo.yml`](.github/workflows/store-promo.yml) | sets a changed `promotional_text.txt` live right away |

- Don't rename `ios.yml`, `app-store.yml`, `app-review-poll.yml` or the jobs `ios` and `Release-Gate`; the pipeline finds them by name.
- Website changes go live with the next app release. To deploy the website again without one: *Actions → Deploy GitHub Pages → Run workflow* on `release`.
- The version in the Xcode project only applies to local builds; the pipeline takes it from `version.json`.
- The workflows call the pipeline at a fixed commit, because it has no version tag yet. Once it has one, use `@v…` instead; Dependabot then proposes updates.

### App Store texts

One file per field in `fastlane/metadata/<locale>/`. `name.txt`, `description.txt` and `keywords.txt` are required for a release. With the pipeline cloned next to this repo, fetch all current texts and review answers from App Store Connect (needs Ruby and once `bundle install` in the pipeline's folder). Do the same whenever someone changed texts there, otherwise the next submission overwrites them:

```bash
ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=<issuer-uuid> ASC_KEY_PATH=<path to AuthKey_XXXXXXXXXX.p8> ../App-Store-App-Release-Template/bin/fastlane download_metadata
```

Check them:

```bash
node ../App-Store-App-Release-Template/scripts/store-metadata.ts
```

### Notes for Apple's review

`fastlane/review_notes.txt` tells Apple what is new, where to find it and how to try it with one device. Every submission puts it into *Notes* of the App Review information, so update it together with the release notes. At most 4000 bytes. The repository is public: contact data stays in App Store Connect.

### One-time setup

1. Secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (App Store Connect team key, role **Admin**) and the variable with the Apple team:

   ```bash
   gh variable set APPLE_TEAM_ID --body 5CZDRHVFCY
   ```

2. Branches, merge settings and branch rules. Without `--apply` the script only shows what it would change:

   ```bash
   node ../App-Store-App-Release-Template/scripts/setup-repo.ts --apply
   ```

3. *Settings → Environments → github-pages*: allow deployments from `release`.

---

## 🔒 Privacy & trust

- No ad SDKs, no custom analytics stack in this distribution.
- All game data stays on device.
- Privacy policy and support pages are available on the [website](https://eliassteffen.github.io/Wizard-Block-Of-Truth/).

> Wizard is a published card game. This app is an independent scoring tool and is not affiliated with the publisher or rights holders of the game.
