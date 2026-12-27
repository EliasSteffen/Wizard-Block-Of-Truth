---
name: wizard-domain
description: >-
  Implements Wizard card game rules via GameCommand, Game, Round, constraints, and
  DomainError in WizardDomain. Use when changing rounds, bets, gots, scoring, dealer
  flow, cloud card flags, game constraints, or DomainError.
disable-model-invocation: true
---

# Wizard Domain — Game Logic

All authoritative game state changes live in **WizardDomain**. UI and network layers call commands; they do not mutate `Game` fields directly.

## State model

- **`Game`** — players, rounds, `currentRoundIndex`, `rules` (`GameRules`), `mode` (`.singlePhone` / `.multiPhone`). `gameConstraints`, `firstRoundBetSumMayEqualHandSize` and `playWithSpecialCards` are views of `rules` kept for older call sites.
- **`GameRules`** (`Rules/GameRules.swift`) — bet-sum rule, `bidding` (`.open` / `.hidden` / `.secret`), `length` (`GameLength`: classic, tournament, short, maximus), `specialCards` (`Set<SpecialCard>`, nine cards; only `.bomb` and `.cloud` change the sheet), `foresight`. Ready-made sets: `GameRulesPreset`. Change them only via `Game.setRules(_:)`; bidding constraints only apply with open bets.
- **`Round`** — `handSize`, `dealer`, `entries` per player, `isFinalized`, `cloudCardResolved`, `bombPlayed` (declared while the round is open via `setBombPlayed`, and set by `finalizeCurrentRound` when `.gotSumEqualsHandSizeMinusOne` was used). Read the Bomb via `round.inferredBombPlayed`, which also infers it for legacy finalized rounds (won-tricks sum == `handSize - 1`).
- **`RoundEntry`** — optional `bet` and `got`; scoring via `pointsDelta()`.
- **`Player`** — `id`, `name`, optional `profileId` (link to a player profile of the app; statistics follow it, not the name).

Files: `Sources/WizardDomain/Models/`, `Sources/WizardDomain/Game/Game.swift`.

## Mutation pattern

Use **`GameCommand`** only:

```swift
try game.apply(.submitBet(playerId: id, roundIndex: 0, bet: 1))
```

Implementation: `Sources/WizardDomain/Game/Commands.swift` (`GameCommand.apply(to:)`).

Never patch `game.rounds[...].entries[...]` from WizardApp or WizardNet except through `apply` / host command pipeline.

## Commands

| Command | When valid |
|---------|------------|
| `startNewGame(startingDealer:)` | No rounds yet; dealer must be a known player. Creates round 1 with `handSize == 1`. |
| `submitBet(playerId:roundIndex:bet:)` | Round not finalized; bet in `0...handSize`. |
| `submitGot(playerId:roundIndex:got:)` | Round not finalized; got in `0...handSize`. |
| `markCloudCardResolved(roundIndex:)` | Round not finalized; sets `cloudCardResolved` (one cloud adjustment per round). |
| `setBombPlayed(roundIndex:played:)` | Host / single-phone only (guests denied by `CommandAuthorizer`). Round must exist (`invalidRoundIndex`) and not be finalized (`roundAlreadyFinalized`); `played: true` needs `playWithSpecialCards` (`specialCardsNotEnabled`). Sets `Round.bombPlayed` so guests see the Bomb in snapshots. |
| `finalizeCurrentRound(roundConstraints:)` | All bets and gots set; runs round constraint validation; marks round finalized; may append next round (hand size up/down per game rules). |
| `editFinalizedRound(roundIndex:entries:bombPlayed:cloudCardPlayed:)` | Host / single-phone only (guests denied by `CommandAuthorizer`). Round must exist (`invalidRoundIndex`) and be finalized (`roundNotFinalized`); Bomb/Cloud need `playWithSpecialCards` (`specialCardsNotEnabled`); `entries` must cover exactly the players (`entriesDoNotMatchPlayers`) with every bet/got set (`missingInputs`) and in `0...handSize`; won tricks sum to `handSize - 1` with Bomb else `handSize`; bet-sum rule from `gameConstraints(forRoundAt:)` unless `cloudCardPlayed`. Atomic: validated on a copy, then replaces `entries`, `bombPlayed`, `cloudCardResolved` (keeps `handSize`, `dealer`, `isFinalized`, other rounds, `currentRoundIndex`). Totals recompute from finalized rounds. |
| `arrangeTable(playerOrder:dealer:)` | Host / single-phone only (guests denied by `CommandAuthorizer`). The current round must be open (`roundAlreadyFinalized`); `playerOrder` names every player exactly once (`entriesDoNotMatchPlayers`), `dealer` is one of them (`unknownPlayerId`). Reorders `players` and sets the dealer of the open round; values and finished rounds stay. With all bets in, a new dealer must still satisfy the Canadian rule. |
| `setTrump(roundIndex:trump:)` | Host / single-phone only (guests denied by `CommandAuthorizer`). Any existing round, finished or not; `nil` removes it. A note only: `Round.trump` never influences rules or scores. |

`finalizeCurrentRound` defaults `roundConstraints` (when nil) to the round's declared Bomb: `[.gotSumEqualsHandSizeMinusOne]` if `bombPlayed`, else `[.gotSumEqualsHandSize]`; explicit constraints win and decide the stored flag. Game constraints (e.g. bet sum ≠ hand size) apply during bidding, not necessarily at finalize—see comments in `Commands.swift`.

## Constraints

- **Game:** `Constraint.GameConstraint` — `.betSumNotEqualHandSize` ("±1 rule": sum of bets must not equal hand size) and `.leadingDealerMayNotEvenBets` ("Canadian rule": only a dealer who leads alone, never for a bet of 0). `game.forbiddenBet(for:inRoundAt:)` gives the one bet a player may not choose.
- **Round:** `Constraint.RoundConstraint` — e.g. `.gotSumEqualsHandSize`, `.gotSumEqualsHandSizeMinusOne` (bomb card).

Defined in `Sources/WizardDomain/Rules/Constraints.swift`. New games default to `gameConstraints: [.betSumNotEqualHandSize]` in `GameStore.createGame`.

Validate with `round.validateConstraints(players:gameConstraints:roundConstraints:)`.

**Which game constraints apply to a round:** always ask `game.gameConstraints(forRoundAt: roundIndex)` (never `game.gameConstraints` directly) when validating bets. With the house rule `firstRoundBetSumMayEqualHandSize` ("Erste Runde darf aufgehen", default off, set at creation via `GameStore.createGame` / `HostSessionService.startGame`) it drops `.betSumNotEqualHandSize` for round 1 (index 0). Change it only via `setFirstRoundBetSumMayEqualHandSize(_:)`, which—like `setGameConstraints(_:)`—throws `constraintsLocked` after the first finalized round.

## Errors

Throw and compare **`DomainError`** (`Sources/WizardDomain/Support/Errors.swift`). Cases include `missingInputs`, `roundAlreadyFinalized`, `roundNotFinalized`, `specialCardsNotEnabled`, `invalidBet`, `constraintNotSatisfied`, etc.

`DomainError` conforms to `LocalizedError` with catalog keys—add matching keys in `Localizable.xcstrings` when exposing new cases to users.
New cases also need a branch in `AppErrorMessage.domainMessage` (exhaustive switch in WizardApp).

## Statistics and forecasts

`Sources/WizardDomain/Statistics/` is pure and derived; nothing of it is stored:

- `GameStandings.swift` — `game.standings`, `winners`, `highlights` (shared places, sharpest bets, biggest round).
- `PlayerStatistics(profileId:games:)` — hits, streaks, tendency, average miss, accuracy by hand size, opponents. Pass games oldest first.
- `BettingHabits` / `GameForecast` — the crystal ball: likely bet, likely miss and final score from this game and past ones. `game.seat(of:)` decides whose past rounds count: the linked profile, or the same name for someone without one. A guess for fun: `nil` before `minimumRounds`, never used for rules or validation, and never reads a bet that is still secret.

## App-only: cloud card UI

Bet/got adjustment when the cloud card is played is orchestrated in `Sources/WizardApp/UI/CloudCardAdjustmentRules.swift` and `CloudCardView.swift`. Persist outcomes via `GameCommand` (`markCloudCardResolved`, bet/got submits, finalize)—domain state remains the source of truth.

## App-only: round editor

Finalized rounds are corrected in `Sources/WizardApp/UI/RoundEditorView.swift`, opened from the score sheet (`ScoreSheetView`, tap a finalized round), from the pencil in `PlayerRoundHistorySheet`, and from "Correct an earlier round" on the game screen (only with a round edit closure: `GameSessionView` passes one for single-phone and the multi-phone host; guest views pass none). Saving sends `.editFinalizedRound` through `store.applyBatch([command])` (on the host, `MultiplayerGameStore` persists it and broadcasts the snapshot).

## Tests

Add cases under `Tests/WizardDomainTests/`. Use `TestSupport.makePlayers(_:)` and `XCTAssertEqual(err as? DomainError, ...)`.

Command cheat sheet and scoring: [reference.md](reference.md).
