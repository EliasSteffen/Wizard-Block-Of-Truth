---
name: wizard-card-play
description: >-
  Explains games with cards on the phones (`GameMode.cardPlay`): the engine in WizardCardPlay, what each seat may see,
  CardTableAuthority, computer players, storing and resuming, and the table screen. Use when changing cards, tricks,
  special cards, turn order, SeatView, CardTableView, HandView or the computer players.
disable-model-invocation: true
---

# Cards on the phones

The app deals, keeps the turn order, enforces the rules, decides the tricks and writes the score sheet. Background and
decisions: `docs/card-play-plan.md`.

## Rules (must not violate)

1. **The score sheet stays the score sheet.** `CardTable` owns the cards and changes `Game` only through `GameCommand`s.
   Never add cards to `Game`, never compute points in the engine.
2. **A phone only gets what its player may see.** `CardTable.view(for:)` is the only way to look at the table. Everything
   that leaves the host, and everything the host's own screen shows, is a `SeatView`. New secret → leave it out there and
   extend `testAViewDoesNotDependOnUnseenCards` in `SimulationTests`.
3. **`CardTable` is not `Codable`**, so it can't be sent by mistake. `Deal` is, for storing on the host.
4. **Rules are decided once.** Screens and computer players read `SeatView.options`; they never work out what is allowed.
5. **The engine has no clock, no randomness and no network.** The deck comes in through `DeckShuffling`. Pauses belong to
   `TrickPresenter` (screen) and `SeatAutopilot` (computer players).

## The way of a move

```
CardTableView → CardTablePlaying.send(SeatAction)
  host:  HostCardTableStore → HostSessionService.submit(.action, from: seat)
  guest: GuestCardTableStore → seatAction message → HostSessionService
→ CardTableAuthority.handle → CardTable.apply (all or nothing) → GameCommands on Game
→ stored on the host (GameSnapshotEntity + CardTableEntity) → every seat gets its own TableSnapshot
```

An action never names a player: the seat comes from the connection. `TableMoment` (round, trick) tells which decision it
was meant for, so a double tap can't play into the next trick (`outdatedAction`).

## Stages

`TableStage` is derived from `Game` and `Deal`, never stored: `readyToDeal → choosingTrump? → bidding → playing …`, and
after a trick `changingBet` (Cloud), `passing` (Juggler), `exchanging` (Witch). `declaring` asks what a card that was just
played stands for (Changeling, Cloud, Juggler).

A new special card or decision: `CardRole` / `PlayedCard` → `Trick` → a stage with its `SeatAction` and `SeatOptions` →
`HeuristicAgent` → `TableActionPanel` and `TableTexts` → `GameRules`/rulebook texts. The switches are exhaustive, the
compiler leads through it. Tests: the rule in `SpecialCardTests`; `SimulationTests` plays it in random games.

## Computer players

- `Player.isComputer`: the seat belongs to the computer for the whole game (chosen in New Game or in the lobby).
- Stand-in (`CardTableAuthority.standIns`): the host lets the computer play for someone whose phone is gone; ends by
  itself when the phone is back. Not stored.
- Both are played by `SeatAutopilot` through the session like everyone's moves. It never deals: people decide when they
  have seen enough of the result, the host deals for a computer dealer.
- One person and computers (`isSolo`): `SoloHostTransport`, nothing is announced in the network, no lobby.
- Games with computer players don't count for statistics and forecasts (`GameArchive.gamesByAge`).

## App layer

| File | Role |
|------|------|
| `CardTable/CardTablePlaying.swift` | What the screen talks to; the host adds `CardTableHosting` |
| `CardTable/HostCardTableStore.swift`, `GuestCardTableStore.swift` | The two implementations |
| `CardTable/CardTableStorage.swift` | Cards of the running game, host only. Cards that don't fit the score sheet → the open round is dealt again |
| `CardTable/TrickPresenter.swift` | Shows the round step by step: shuffling, dealing, each card, who wins, cards go to the winner. `SeatAutopilot.comfortablePace` has to leave time for that |
| `CardTable/TableRing.swift` | Who sits where around the table, how their cards lie in the middle and how large they can be |
| `CardTable/CardFan.swift` | Cards held in a hand, for the own hand and the backs of the others |
| `CardTable/TableTexts.swift` | All texts of the table |
| `UI/CardTable/` | `CardTableView` (whole screen), `TableRingView` (table, seats, hands of the others, deck), `SeatTile`, `TrickView` (cards of the trick, above the whole screen), `HandView`, `TableActionPanel`, `RoundResultView`, `CardFaceView`, `CardBackView`, `CardGuideView` (what the cards do) |
| `UI/GameSessionContainerView.swift` | Opens the table; an unfinished card game always needs its session |

### What the screen shows

- The screen lags behind the table on purpose. Take cards and won tricks from `TrickPresenter` (`scene`, `dealing`,
  `heldCards`, `wonTricks`), not from `SeatView`, or the result shows before the last card has landed. Nobody plays while
  `isBehind`.
- Everyone sits around the table, the own seat at the bottom, play goes clockwise, and the seat whose turn it is glows.
  The own seat looks like the others and is called "You" (`TableTexts.label`), because a host without a name is just
  "Host". Sizes and places come from `TableRing`; its test checks that nothing is covered from two to six players.
- The table is tilted away: whatever lies on it uses `lyingOnTheTable()`. Players and cards in a hand stay upright.
- What happens is shown by moving cards, not by texts: a card flies out of its hand, a finished trick is pushed together,
  turned over and goes to the winner's small pile. VoiceOver hears it instead (`announce`).
- `TrickView` stays the same view for the whole round. Put into another branch it loses its state and the cards appear
  without their flight. All positions are in `TableSpace`.
- A bet is one tap on a number (`NumberRows`), without a prompt or a button. Only who hasn't tapped after eight seconds
  gets a dialog, once per round.
- Words instead of codes: "Bet 1", never "0/1". Won tricks are cards in a pile, no numbers.
- Every card is built the same way (`CardFaceView`): value or first letter of the name in the corner, and every card
  without a number says its name on violet ground. Any card can be tapped for an explanation (`TableTexts.explanation(of:)`).

## Several phones

Seats, lobby, reconnects and session end are those of `wizard-multiplayer`. Differences: guests need the capability
`cardPlay` in `hello` (app 1.4; older apps are told to update), every seat needs a phone or the computer before the start
(`HostSessionError.openSeats`), nobody enters or corrects values, and `GameCommand`s from guests or the host's score sheet
are refused.
