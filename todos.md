# Todos

- [x] Add Multiphone mode
- [x] Add Game rules for each card (rulebook tab, special cards)
- [x] Add Gamemode, which hides what the other players have bet until all bets are in or the round is finished (hidden / secret bets)
- [x] Player profiles with statistics across games
- [x] Cards on the phones: whole games without a deck, in the local network or against bots (`docs/card-play-plan.md`)
- [ ] Cards on the phones over the internet (plan section 10)
- [ ] App Store screenshots of the card table
- [x] New App Store screenshots of the redesign (`fastlane/screenshots/`, README, website)

- reihenfolge ist anders, wenn es ein multi phone game ist.
  - zuerst das game erstellen mit den players
  - dann joinen die guests
  - dann werden die namen (durch die guests beim joinen) festgelegt
  - dann wird der dealer festgelegt und die letzten änderungen in den regeln gespeichert
  - dann das game starten

## Multi-Phone

- Works only with phones in the same local network (wire protocol v3; all phones need app 1.3, others are told to update).
- One host device is the source of truth; one hosted session at a time per device.

**Host**:
- Create/select game
- Arrange seats in the lobby: name phone-less players, reorder seats, unassign (kick) a guest's seat
  - Guests with a phone join via local network discovery (tap the session — no code typing; the code only identifies the session) and pick an open seat with their name
  - Players without a phone do not need a device; host enters their bets and tricks in the game session
- Give seats a player profile, set dealer and rules, then start (not every seat needs a device)
- Advance rounds / finalize round
- Change the dealer and the seating order while a round is open
- Note the trump of a round (optional)
- Edit/undo: can correct any single value; bulk entry sheets only cover phone-less players
- Declares Bomb / Cloud card on the host game screen
- Starts and ends a multiplayer session ("End session"); the session also ends automatically when the game is finished
- Session survives an app relaunch / screen lock (same code, guests reconnect automatically)
- Broadcasts authoritative `currentGame` snapshots to joined guests after every accepted command

**Guest**:
- Read-only view of game state + scoreboard
- Can submit (own seat, current round, round not finalized):
  - their own bet while not all bets are in (a bet that makes the bets add up to the hand size is rejected)
  - their own won tricks once all bets are in, until the host finalizes the round
- Cannot: create/select games, change players, change dealer, edit other players' inputs, run host-only commands
- If disconnected, reconnects automatically with the saved token and receives the latest `currentGame` snapshot
- Keeps a read-only copy of the final scoreboard when the game finishes

## Cards on the phones

- The third kind of game ("Digital") next to the score sheet on one phone ("Normal") and on several ("Multi-Phone")
- Setting up starts with "Who are you?": a profile, or a new one. Then profiles, open seats and bots
- Three to six players, bots included
- Same local network and lobby as Multi-Phone, but every seat needs a phone (app 1.4) or a bot
- The app deals, keeps the turn order, enforces the rules and writes the score sheet; nobody enters or corrects values
- Every phone, the host's included, only gets what its player may see
- The next round is dealt as soon as every phone has shown the result of the last one
- When a phone is gone, the host may let a bot play that seat until the phone is back
- The cards are stored on the host after every move: the table can be closed and opened again in the middle of a trick
- One person and bots: no lobby and no network, and not shown as a multi-phone game
- Games with bots don't count for statistics and forecasts
