# Game Rules and Boards

The rules engine is `backend/src/engine/engine.ts`. The Flutter app mirrors the
same maths for offline games in `app/lib/engine/`. This document is the
specification both implementations follow.

## At a glance

- 4 players, 4 tokens each, on a classic 15×15 cross board. The same board
  also seats a 2-player head-to-head match.
- 6 players, 4 tokens each, on a dedicated hexagonal board.
- Roll one die per turn. A six releases a token from the yard.
- Move a token forward by the die value; land on an opponent to send it back to
  its yard.
- Safe squares protect tokens from capture.
- A token must reach the centre with the **exact** roll.
- First player to bring all four tokens home wins. Remaining players keep
  playing for second, third, and so on; the match ends when one player is left.

## Board geometry

### Four-player board

| Property | Value |
| --- | --- |
| Shared loop | 52 squares |
| Ring squares travelled per player | 51 (`0..50`) |
| Start squares (global index) | `0, 13, 26, 39` |
| Safe squares (global index) | `0, 8, 13, 21, 26, 34, 39, 47` |
| Home column | positions `51..55` |
| Home / centre | position `56` |
| Tokens per player | 4 |

A 2-player match uses the same board with seats 0 and 1 (two adjacent
corners); the engine requires either 2 or 4 players in 4-player mode and
exactly 6 in hexagonal mode.

Each seat's global square for a local ring position `p` is
`(startOffset[seat] + p) mod 52`. A token at ring position `50` has completed
51 shared squares and turns into its private home column at positions `51..55`;
position `56` is the centre.

The four safe squares are each seat's start square plus the star square eight
steps later.

### Six-player board

The six-player board is **not** a stretched four-player board. It has its own
hexagonal track, start spacing, safe squares and movement maths.

| Property | Value |
| --- | --- |
| Shared loop | 60 squares |
| Ring squares travelled per player | 59 (`0..58`) |
| Start squares (global index) | `0, 10, 20, 30, 40, 50` |
| Safe squares (global index) | every 5th square: `0, 5, 10, … 55` |
| Home column | positions `59..63` |
| Home / centre | position `64` |
| Tokens per player | 4 |

Six arms of ten shared squares each; each seat starts at the mouth of its arm
and travels once around the hexagon before entering its own five-square home
column and the centre.

### Position encoding

A token position is a single integer:

| Value | Meaning |
| --- | --- |
| `-1` | In the yard (not yet released) |
| `0 .. ringSteps-1` | On the shared ring, counted from that player's start |
| `ringSteps .. home-1` | In the player's private home column |
| `home` | Finished at the centre |

`ringSteps` is 51 for 4 players and 59 for 6 players; `home` is 56 and 64.

## Turn sequence

1. **Roll.** The server (or local engine) generates `1..6`.
2. **Resolve.**
   - Three consecutive sixes by the same player (when enabled) forfeit the
     turn immediately.
   - If no token can legally move with the rolled value, the turn passes
     automatically.
   - Otherwise the player selects one legal move.
3. **Move.** The engine applies it, resolves captures, checks for a finished
   token and a finished player.
4. **Next turn.** The same player rolls again after a six, a capture, or a
   token reaching home (each independently configurable). Otherwise play passes
   clockwise to the next seat.

## Releasing a token

With `requireSixToEnter` on (the default), a token leaves the yard only when
the player rolls a six. It is placed on the player's **start square** (position
`0`). A six that releases a token still grants another roll when
`extraTurnOnSix` is on.

## Movement and legality

A move is legal when all of the following hold:

- It is the player's turn and the phase is `move`.
- The token belongs to that player and is either in the yard or not finished.
- From the yard: the die shows a six (when required), and the start square is
  available.
- On the board: `to = from + die`, and `to <= home` when
  `exactRollToFinish` is on.
- The destination is not an opponent blockade (only if `blockadeEnabled`).
- The destination is not already occupied by the player's own token (only if
  `allowStacking` is off).
- The destination is not the centre unless the token is arriving exactly.

`getLegalMoves(state)` returns an empty list unless it is a human/AI seat's move
phase, and it is the only source the UI and AI use to offer or choose moves.
The server re-validates every submitted move; a client cannot invent one.

### Captures

Landing on a shared-ring square occupied by one or more opponent tokens sends
**all** of those tokens back to their yard, unless:

- The square is safe and `captureOnSafe` is off (default), or
- The square is in a home column (home columns are private; no captures).

A capture grants another roll when `extraTurnOnCapture` is on.

### Safe squares

Safe squares are global track indices listed by `boards.ts`. On a safe square a
token cannot be captured (default) and is marked with a shield in the UI. Safe
squares do not block movement and can be shared.

### Finishing

A token reaches home only by an exact roll into the centre. When a token
finishes, `extraTurnOnFinish` grants another roll. A player who brings all four
tokens home is added to `state.rankings`.

The match ends when only one player still has unfinished tokens; that player is
appended as the last ranking. `winnerId` is the first entry of `rankings`.

## Default rule set

```ts
{
  requireSixToEnter: true,
  extraTurnOnSix: true,
  extraTurnOnCapture: true,
  extraTurnOnFinish: true,
  threeSixesForfeit: true,
  exactRollToFinish: true,
  allowStacking: true,
  blockadeEnabled: false,
  captureOnSafe: false,
}
```

The engine accepts a partial `RuleSet` when a game is created. The shipped
online rooms and the mobile client use the defaults above; the overrides exist
for programmatic callers and tests that need a different variant.

| Rule | Effect when enabled |
| --- | --- |
| `requireSixToEnter` | Only a six releases a token |
| `extraTurnOnSix` | Roll again after a six |
| `extraTurnOnCapture` | Roll again after a capture |
| `extraTurnOnFinish` | Roll again after sending a token home |
| `threeSixesForfeit` | Third consecutive six loses the turn (and does not move) |
| `exactRollToFinish` | Overshooting the centre is not allowed |
| `allowStacking` | Two of your own tokens may share a square |
| `blockadeEnabled` | Two or more opponents on a square block entry |
| `captureOnSafe` | Landing on a safe square can capture (non-standard) |

> **Note on triple sixes:** the third six is resolved *before* a move. The turn
> is forfeited, `sixStreak` resets, and the next seat rolls. A `tripleSix` event
> is emitted so the client can show a message.

## AI behaviour

`chooseAiMove(state, difficulty, rng)` only considers `getLegalMoves(state)`, so
the AI can never cheat or make an illegal move.

All difficulties share a base score:

- captures, finishing, entering the home column, releasing a token, landing on
  a safe square, forward progress, and advancing the leading token;
- duplicated options (for example four identical tokens in the yard) are
  collapsed so a single board outcome is not overweighted.

| Difficulty | Behaviour |
| --- | --- |
| **Easy** | Base score plus large random noise; 35% of the time it plays a random legal move. |
| **Medium** | Base score plus immediate threat changes, small random noise. |
| **Hard** | Weighted threat model: values escaping danger, penalises a token left under a double threat, prefers captures of advanced tokens, keeps a spare token in the yard when several are exposed, and prefers safe destinations. |

The AI never sees opponents' hidden information because there is none: all
tokens are public. The only hidden value in the game is the next dice roll,
which is generated by the server at roll time.

## Event stream

Every accepted action returns a list of events, which the client uses for
animation and sound:

| Event | Payload |
| --- | --- |
| `rolled` | `seat`, `value`, `autoPass` |
| `tripleSix` | `seat` |
| `moved` | `seat`, `token`, `from`, `to`, `captured[]`, `finishedToken`, `toSafe` |
| `turn` | `seat`, `extra` |
| `playerFinished` | `seat`, `rank` |
| `gameFinished` | `rankings`, `winnerId` |

Sequence number `state.seq` increments on every transition; clients ignore a
`GameView` whose `seq` is not newer than the one they hold.
