# Wizard Domain — Reference

## GameCommand cheat sheet

```swift
.startNewGame(startingDealer: UUID)
.submitBet(playerId: UUID, roundIndex: Int, bet: Int)
.submitGot(playerId: UUID, roundIndex: Int, got: Int)
.markCloudCardResolved(roundIndex: Int)
.setBombPlayed(roundIndex: Int, played: Bool) // host-only Bomb declaration on the open round
.finalizeCurrentRound(roundConstraints: [Constraint.RoundConstraint]? = nil)
.editFinalizedRound(roundIndex: Int, entries: [UUID: RoundEntry], bombPlayed: Bool, cloudCardPlayed: Bool) // host-only correction
```

Helpers: `game.gameConstraints(forRoundAt:)` (game constraints for bidding in that round), `round.inferredBombPlayed` (stored or inferred Bomb flag).

`Game.apply(_:)` and `GameCommand.apply(to:)` are equivalent entry points.

## Scoring (`RoundEntry.pointsDelta()`)

Requires both `bet` and `got`; otherwise throws `DomainError.missingInputs`.

- **Exact match** (`bet == got`): `20 + 10 * bet`
- **Mismatch**: `-10 * abs(bet - got)`

## Constraint summary

| Constraint | Meaning |
|------------|---------|
| `.betSumNotEqualHandSize` (game) | Sum of all bets ≠ `handSize` (waived for round 1 when `Game.firstRoundBetSumMayEqualHandSize`; use `game.gameConstraints(forRoundAt:)`) |
| `.leadingDealerMayNotEvenBets` (game) | A dealer who leads alone may not make the bets add up to `handSize`; a bet of 0 is always fine |
| `.gotSumEqualsHandSize` (round) | Sum of all gots = `handSize` |
| `.gotSumEqualsHandSizeMinusOne` (round) | Sum of all gots = `handSize - 1` (bomb) |

## Player count

`Game` initializer validates player count (typically 2–6); violations throw `DomainError.invalidPlayerCount`.

## Legacy JSON

`Round` decoding tolerates missing `cloudCardResolved` (defaults to `false`). `Game` decoding tolerates missing `firstRoundBetSumMayEqualHandSize` (defaults to `false`). `Round` decoding tolerates missing `bombPlayed` (defaults to `false`; use `inferredBombPlayed` for legacy rounds). `Game` stores the rules as flat fields and still writes the ones of 1.2 (`playWithSpecialCards`, `gameConstraints`, …) next to the new ones, so games from 1.2 open unchanged. Preserve backward compatibility when changing `Codable` models—add tests like `testRoundDecodesLegacyJSONWithoutCloudCardResolved` in `GameFlowTests.swift`.
