# Card play on the phones: implementation plan

Status: built in version 1.4, sections 1 to 9 including the special cards. Internet play (section 10) is open. Not
done yet: the manual test on three real iPhones (section 11). How the code works today is described in the project skill
`wizard-card-play`; this document keeps the reasons.

**What turned out different from the plan**

| Plan | Built |
| :--- | :--- |
| Special cards in a later release | in the same release |
| Rules marked "check" | settled with the publisher's rules: left of the dealer bids first and leads the first trick, the first Wizard wins, the first Jester wins among Jesters, the dealer picks after a turned-up Wizard |
| `SeatView.others`, `previousTrick` | `seats` (everyone, the own seat included) and `lastTrick` |
| `CardDealEntity`, `CardTableRepository` | `CardTableEntity` and the struct `CardTableStorage`; there is only one implementation, so no protocol |
| `CardTablePlaying` with connection state and reason codes | it has `snapshot`, `isReady` and `refusal`; what only the host may do is in `CardTableHosting` |
| `PreviewCardTableStore` | not needed, the parts of the screen have their own previews |
| Host may let the computer step in after 30 seconds | right away, the host sees best whether somebody comes back |
| Bots only for drop-outs and solo practice | also for open seats in the lobby (`Player.isComputer`) |

**Goal:** play a whole game without physical cards. Every player holds their hand on their own iPhone, the app deals,
keeps the turn order, enforces the rules, decides the tricks and writes the score sheet. First on the local network,
later over the internet without touching rules or screens.

## 1. Scope

| In the first release | Later | Not planned |
| :--- | :--- | :--- |
| 2–6 players, one iPhone each, same local network | The nine special cards (section 9) | Players without a phone in this mode |
| All lengths, all three bidding styles, ±1 and Canadian rule, Foresight | Internet play (section 10) | Moving the host role to another phone mid-game |
| Reconnect, host relaunch, a bot for a player who drops out | iPad layout | Chat, matchmaking, rankings |
| Solo practice against bots | | |

The score sheet modes (one phone, several phones) stay exactly as they are.

## 2. Decisions that shape everything

1. **The score sheet stays the score sheet.** `Game` keeps bets, won tricks and points. A new type, `CardTable`, owns the
   cards and writes to `Game` only through the existing `GameCommand`s. Scoring, history, statistics, profiles, the
   score sheet view and the game-over screen therefore work without a second implementation.
2. **A phone only ever receives what its player may see.** Today the host sends the complete `Game` to every guest and
   the views hide secret bets. That is not good enough for hands. The host sends each seat its own `SeatView`, and the
   wire format has no type that could carry someone else's cards.
3. **The host's own screen also gets only a `SeatView`.** One screen for host and guests, and the host can't see other
   hands by accident.
4. **The rules are decided in one place.** `SeatView.options` tells the screen what the player may do right now. No view
   repeats a rule. (The score sheet has such a mirror: `GuestEntryPhaseResolver` next to `CommandAuthorizer`.)
5. **The engine has no clock, no randomness of its own and no network.** The shuffled deck comes in through a protocol.
   Pauses and animations belong to the screen. Every game can be replayed exactly in a test.
6. **Protocols only where there are two real implementations** (including the one tests use). Rules are plain functions.

## 3. Modules

```mermaid
graph TD
  App[WizardApp: screens, stores, SwiftData] --> Net[WizardNet: sessions, wire, transports]
  App --> Play[WizardCardPlay: cards, turns, tricks, seat views - NEW]
  App --> Domain[WizardDomain: score sheet, rules, statistics]
  Net --> Play
  Net --> Domain
  Play --> Domain
```

`WizardCardPlay` imports only `Foundation` and `WizardDomain`.

**Problem to fix first:** the Xcode target compiles all files of all modules into one single module. The boundaries
above are only checked by `swift test`, and every new file needs a manual entry in `project.pbxproj`. Pull request 1 makes
the app target link the package's modules instead.

## 4. The engine (`WizardCardPlay`)

```
Cards/   Suit, PlayingCard, Deck, DeckShuffling
Tricks/  Trick (lead suit, winner), LegalMoves
Table/   CardTable, Deal, TableStage, SeatAction, CardPlayError
View/    SeatView, SeatOptions
Agents/  SeatAgent, HeuristicAgent
```

### Cards

```swift
/// Every card exists once, so the value itself identifies it. The suit of a Wizard or Jester only picks the artwork.
public enum PlayingCard: Hashable, Codable, Sendable {
  case number(Suit, Int)      // 1…13
  case wizard(Suit)
  case jester(Suit)
  case special(SpecialCard)   // section 9
}

public protocol DeckShuffling: Sendable {
  func shuffled(_ deck: [PlayingCard]) -> [PlayingCard]
}
```

Implementations: `SystemShuffler` in the app; a seeded and a stacked one in tests. (`Card` and `Cards` already exist in
`WizardDomain` for two texts, hence `PlayingCard`.)

### The table

```swift
public struct CardTable: Hashable, Sendable {          // deliberately not Codable, see section 6
  public private(set) var game: Game
  private(set) var deal: Deal?                          // hands, turned-up card, trump, tricks

  public var stage: TableStage { get }                  // derived, never stored
  public mutating func apply(_ action: SeatAction, by seat: UUID, shuffler: some DeckShuffling) throws
  public func view(for seat: UUID) -> SeatView
}

public enum SeatAction: Hashable, Codable, Sendable {
  case deal
  case chooseTrump(Suit)
  case bet(Int)
  case play(PlayingCard)
}
```

- An action does not name a player. The seat comes from the authenticated connection, so nobody can act for someone else.
- `apply` works on a copy and is all or nothing, like `applyHostCommands` today.
- Undealt cards are not kept, so they can't leak.

### Turn order

```mermaid
stateDiagram-v2
  [*] --> readyToDeal
  readyToDeal --> choosingTrump: deal, a Wizard is turned up
  readyToDeal --> bidding: deal, anything else
  choosingTrump --> bidding: dealer picks a suit
  bidding --> playing: last bet
  playing --> playing: card played, trick decided, winner leads
  playing --> readyToDeal: last trick, round is written to the score sheet
  playing --> finished: last trick of the last round
```

| Step | Commands sent to `Game` |
| :--- | :--- |
| Trump known | `setTrump` |
| Bet | `submitBet`, after checking the turn and `game.forbiddenBet(for:inRoundAt:)` |
| Last trick | `submitGot` for everyone, then `finalizeCurrentRound` (its check "won tricks = hand size" is a free safety net) |

- Open bidding goes in turn, starting left of the dealer. With *Revealed together* and *Secret to the end* everyone bets at
  the same time.
- The next dealer taps "Deal". The host can do it for them.
- Foresight round: everyone sees all cards but their own. There is nothing to decide after the bets, so the engine plays
  the only trick itself.

### Rules to implement

| Rule | Source |
| :--- | :--- |
| 60 cards: 1–13 in four suits, four Wizards, four Jesters | rule sites, `GameLength` |
| Left of the dealer bids first and leads the first trick | `Rules.playersInBettingOrder` for the bids; lead: **check** |
| Follow the lead suit if you can; Wizard and Jester are always allowed | rule sites |
| Wizard led: no lead suit, everyone plays what they like | rule sites |
| Jester led: the next card that is not a Jester sets the lead suit; if it is a Wizard, there is none | rule sites |
| First Wizard wins, then the highest trump, then the highest card of the lead suit | first Wizard: **check** |
| Only Jesters: the first one wins | **check** |
| Turned-up Jester, or no card left: no trump | `Trump.noTrump` |
| Turned-up Wizard: the dealer looks at their hand and picks the suit | **check** |
| Two players: same rules, at most 20 rounds. The box says 3–6 players, the app already allows two | `GameLength` |

**Check** means: compare with the printed rulebook before pull request 3. The publisher's PDF could not be opened while
writing this plan.

### What a seat sees

```swift
public struct SeatView: Hashable, Codable, Sendable {
  let seat: UUID
  let game: Game                     // bets that are still secret are removed
  let stage: TableStage
  let hand: [PlayingCard]            // empty in a Foresight round
  let others: [UUID: PublicSeat]     // card count, won tricks, "has bet", open cards in a Foresight round
  let turnedUp: PlayingCard?
  let trick: Trick?
  let previousTrick: Trick?
  let options: SeatOptions           // nothing / deal / choose trump / bet(allowed) / play(allowed cards)
}
```

### Bots

```swift
public protocol SeatAgent: Sendable {
  func action(for view: SeatView) -> SeatAction?
}
```

A bot gets a `SeatView`, so it can't cheat. A random one drives the test games; `HeuristicAgent` counts sure tricks to bet
and then plays to hit that bet.

## 5. Sessions and wire format (`WizardNet`)

### One session, two kinds of content

`HostSessionService` (887 lines) mixes seats, sockets and heartbeat with score sheet commands. Adding cards there, or
copying it, would both be debt. The game-specific part moves behind a protocol:

```swift
/// What a hosted session is about. The session owns seats, connections, revisions and heartbeat.
@MainActor
public protocol SessionAuthority: AnyObject {
  var game: Game { get }
  var requiredCapability: SessionCapability? { get }
  func start(dealer: UUID, rules: GameRules) throws
  func editSeats(_ edit: (inout Game) throws -> Void) throws
  func handle(_ request: GuestRequest, from seat: UUID) -> MultiplayerReasonCode?   // nil = accepted
  func snapshot(for seat: UUID, revision: Int) -> WirePayload
}
```

- `ScoreSheetAuthority`: today's behavior, moved. Uses `CommandAuthorizer` as before.
- `CardTableAuthority`: wraps a `CardTable`, answers every seat with its own `SeatView`, runs the bots.

`HostSessionTransport.send(_:to:)` already addresses single connections, so the transports don't change.

### Messages

| New | Direction | Content |
| :--- | :--- | :--- |
| `seatAction` | guest → host | token, command id, `SeatAction`, round and trick it was meant for |
| `seatView` | host → one guest | revision, `SeatView` |
| `hello.capabilities` (optional field) | guest → host | `["cardPlay"]` |
| `joinLobby.kind` (optional field) | host → guest | score sheet (default) or card play |

The round and trick number protect against a double tap: whoever wins a trick leads the next one, so a second tap would
otherwise play another card.

### App 1.3 keeps working

The protocol version stays 3. A card session refuses a guest without the capability with the existing `versionMismatch`,
which 1.3 already shows as "update the app". 1.3 ignores the two optional fields. Score sheet sessions between 1.3 and 1.4
keep running. New message types only go to phones that announced the capability.

New reason codes: `notYourTurn`, `mustFollowSuit`, `cardNotInHand`, `outdatedAction`, each with English and German text.

### Trust

The host's phone is the authority and technically knows all cards. The connection is unencrypted, as it is today, so
someone recording the Wi-Fi traffic could read hands. Both are acceptable among friends in one room. Internet play needs
encryption.

## 6. App layer (`WizardApp`)

### Storing

- `GameMode` gets the case `.cardPlay`. (`MultiplayerCoordinator.startHosting` currently sets every hosted game to
  `.multiPhone`; that has to respect the new case.)
- The score sheet is stored as today in `GameSnapshotEntity`.
- The cards of the running round go into a new entity `CardDealEntity` on the host only, saved together with the game and
  deleted at the end. If it doesn't match the stored round, that round is dealt again.
- `CardTable` is not `Codable`. Storing uses a separate `CardDealRecord`, so a table can't be sent by mistake.

```swift
@MainActor protocol CardTableRepository {
  func load(gameID: UUID) throws -> CardTable?
  func save(_ table: CardTable) throws
  func deleteDeal(gameID: UUID) throws
}
```

### What the screens talk to

```swift
@MainActor protocol CardTablePlaying: AnyObject, Observable {
  var view: SeatView? { get }
  var connection: TableConnection { get }        // live, reconnecting, ended
  var isSending: Bool { get }
  var rejection: MultiplayerReasonCode? { get }
  func send(_ action: SeatAction)
}
```

Implementations: `HostCardTableStore`, `GuestCardTableStore`, `PreviewCardTableStore`. Solo practice is a host store without
a listener.

### Screens (`UI/CardTable/`)

| Part | Notes |
| :--- | :--- |
| New game | third choice next to one phone and several phones |
| Lobby | `MultiplayerLobbyView`; start needs a phone or a bot on every seat |
| `CardTableView` | others on top with bet, tricks and card count; trick and trump in the middle; own hand below |
| `HandView` | up to 20 cards (three players, round 20): two overlapping rows. Tap raises a card, a second tap or a drag plays it. Forbidden cards are dimmed |
| `CardFaceView` | drawn in SwiftUI; own art for Wizard, Jester and special cards already exists (`card.*`) |
| Bets and trump | `NumberGrid` with the allowed bets, four suit buttons |
| Round end, game over | `GameSessionScoreboardView`, `ScoreSheetView`, `GameOverView` |
| `TrickPresenter` | keeps a finished trick visible for about 1.5 seconds before the next one; clock injected |

- Every suit has a symbol as well as a color.
- VoiceOver reads each card and whether it can be played.
- A stored card game opens read-only: nobody corrects rounds the app counted itself.

## 7. When someone drops out

| Situation | Behavior |
| :--- | :--- |
| Guest locks the phone or loses Wi-Fi | seat stays reserved, automatic reconnect (exists), full `SeatView` on return |
| It is that player's turn | the others see who they are waiting for; after 30 seconds the host may let a bot play until the player returns |
| Host's phone sleeps or the app is in the background | iOS stops the session, guests see "waiting for the host"; the screen stays awake during play (exists) |
| Host app is closed | resume from the stored deal: same code, same hands |
| Guest leaves for good | bot takes the seat or the host ends the game |

## 8. Pull requests

Each one is green on its own and goes to `develop`. Nothing is visible to players before number 8. There is no feature flag:
urgent fixes for the live version come from `hotfix/*`, as the README describes.

| # | Content | Size | Done when |
| :--- | :--- | :--- | :--- |
| 1 | Xcode target links the package modules | S | simulator build and tests green, app unchanged |
| 2 | `SessionAuthority`, `ScoreSheetAuthority` | M | all existing network tests pass **without edits** |
| 3 | Engine: cards, tricks, legal moves | M | rule table from section 4 covered by tests |
| 4 | Engine: `CardTable`, `SeatView`, random agent | L | simulated games and secrecy tests pass (section 11) |
| 5 | Messages, capability, `CardTableAuthority` | M | host and three guests play a whole game over the mock transport |
| 6 | Storing, coordinator, stores, resume | M | host relaunch in the middle of a trick continues the same hands |
| 7 | Table screen, hand, card faces | L | previews for 2–6 players, 1–20 cards, light and dark |
| 8 | New game, lobby, round end, game over | M | **first playable version**, tested on real iPhones |
| 9 | Drop-outs, bots, solo practice | M | table in section 7 |
| 10 | Animations, haptics, accessibility | M | playable with VoiceOver |
| 11 | Rulebook, store texts, privacy page, project skill `wizard-card-play` | S | **ready to release** |
| 12–14 | Special cards in three steps (section 9) | L | own release |

## 9. Special cards

They need decisions in the middle of a round. The engine is ready for that because the dealer's trump choice is already such
a decision. Until they are built, this mode doesn't offer them.

| Step | Cards | What is new |
| :--- | :--- | :--- |
| 12 | Dragon, Fairy, Bomb, Changeling | other trick winners, no winner, choice while playing |
| 13 | Werewolf, Vampire, Cloud | swap before the bets, copy of the trump card, bet ±1 after the trick (`markCloudCardResolved`) |
| 14 | Juggler, Witch | cards change hands after the trick |

The app's texts describe the basic effect, but not the combinations, for example Dragon with Bomb, a special card that is
led or turned up as trump, or Juggler in the last trick. These need the printed rules before step 12.

## 10. Internet play later

What changes: a new pair of transports behind `HostSessionTransport` and `GuestSessionTransport`, created by the existing
`MultiplayerTransportFactory`, and a way to find a game that isn't Bonjour. Engine, messages, stores and screens stay.

The open question for then is who runs the table:

- **The host's phone**, with data relayed by Game Center or an own relay server. Little work, but the game stops whenever
  the host's phone sleeps.
- **A server.** Most reliable, but it has running costs and needs a privacy review. The engine could run there. First
  `WizardDomain` would have to lose its localized texts, which only exist on Apple platforms.

Nothing is built for this now.

## 11. Tests

| Kind | What it proves |
| :--- | :--- |
| Rule tables | trick winner, legal cards, trump, for every row in section 4 |
| Simulation | thousands of seeded games with random legal moves, 2–6 players, every length and bidding style: no card twice, always a legal move, tricks add up, the game ends |
| Secrecy | swap cards a seat can't see: its `SeatView` must stay identical |
| Wire | round trip of every message; 1.3 `hello` without capability is refused politely; size of the largest view |
| Session | whole game over the mock transport, connection lost at every stage, double tap, action out of turn |
| App | stores, resume, `TrickPresenter` with a fake clock, texts in both languages |
| By hand | three real iPhones: one game, lock a phone, close the host app |

Tests run on GitHub (`test.yml`), because they need macOS.

## 12. Risks

| Risk | Answer |
| :--- | :--- |
| Refactoring the session breaks the live multi-phone mode | separate pull request, existing tests unchanged as the yardstick |
| Linking modules disturbs the release build (project and package share a folder) | first pull request, small; if it fails, folder references so that new files join automatically |
| 20 cards on a small iPhone | build `HandView` first in pull request 7 and try it on the smallest device |
| Host's phone sleeps | clear message, resume; moving the host role stays out of scope |
| Special card combinations are unclear | own release, rules settled beforehand |
