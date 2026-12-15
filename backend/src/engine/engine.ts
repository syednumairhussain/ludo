import { boardSpec, globalIndex, isSafeCell } from './boards.js';
import {
  DEFAULT_RULES,
  GameError,
  TOKENS_PER_PLAYER,
  type ActionResult,
  type BoardSpec,
  type GameEvent,
  type GameMode,
  type GameState,
  type LegalMove,
  type Player,
  type PlayerInit,
  type RandomFn,
  type RuleSet,
} from './types.js';

export interface CreateGameInput {
  id: string;
  mode: GameMode;
  players: PlayerInit[];
  rules?: Partial<RuleSet>;
  now?: string;
}

export function createGame(input: CreateGameInput): GameState {
  const spec = boardSpec(input.mode);
  // The 4-player board also seats a head-to-head 2-player match; the
  // hexagonal board is always played with all six seats.
  const allowed = input.mode === 4 ? [2, 4] : [input.mode];
  if (!allowed.includes(input.players.length)) {
    throw new Error(`Mode ${input.mode} requires ${allowed.join(' or ')} players`);
  }
  const ids = new Set(input.players.map((p) => p.id));
  if (ids.size !== input.players.length) {
    throw new Error('Player ids must be unique');
  }
  const now = input.now ?? new Date().toISOString();
  const players: Player[] = input.players.map((p, seat) => ({
    id: p.id,
    name: p.name,
    seat,
    isAI: Boolean(p.isAI),
    difficulty: p.difficulty ?? 'medium',
    color: spec.colors[seat],
    connected: true,
    tokens: Array(TOKENS_PER_PLAYER).fill(-1),
    finished: 0,
  }));
  return {
    version: 1,
    id: input.id,
    mode: input.mode,
    rules: { ...DEFAULT_RULES, ...input.rules },
    players,
    turn: 0,
    phase: 'roll',
    dice: null,
    sixStreak: 0,
    rankings: [],
    seq: 0,
    winnerId: null,
    createdAt: now,
    updatedAt: now,
  };
}

export function cloneState(state: GameState): GameState {
  return structuredClone(state);
}

export function diceFrom(rng: RandomFn): number {
  const value = 1 + Math.floor(rng() * 6);
  return Math.min(6, Math.max(1, value));
}

function touch(state: GameState): void {
  state.seq += 1;
  state.updatedAt = new Date().toISOString();
}

// Home value depends only on the mode; cached per-mode lookups avoid passing
// the spec around. homeFor() is kept tiny and pure.
const homeCache = new Map<GameMode, number>();
export function homeFor(mode: GameMode): number {
  const cached = homeCache.get(mode);
  if (cached !== undefined) return cached;
  const home = boardSpec(mode).home;
  homeCache.set(mode, home);
  return home;
}

export function finishedCount(player: Player, mode: GameMode): number {
  const home = homeFor(mode);
  return player.tokens.filter((t) => t === home).length;
}

function syncFinished(state: GameState): void {
  const home = homeFor(state.mode);
  for (const p of state.players) {
    p.finished = p.tokens.filter((t) => t === home).length;
  }
}

function nextActiveSeat(state: GameState, from: number): number {
  const n = state.players.length;
  for (let i = 1; i <= n; i++) {
    const seat = (from + i) % n;
    if (!isFinishedSeat(state, seat)) return seat;
  }
  return from;
}

function isFinishedSeat(state: GameState, seat: number): boolean {
  return finishedCount(state.players[seat], state.mode) === TOKENS_PER_PLAYER;
}

function assertTurn(state: GameState, playerId: string): Player {
  if (state.phase === 'finished') {
    throw new GameError('GAME_OVER', 'The game has already finished');
  }
  const player = state.players[state.turn];
  if (!player || player.id !== playerId) {
    throw new GameError('NOT_YOUR_TURN', 'It is not your turn');
  }
  return player;
}

/**
 * All legal moves for the player whose turn it is, given the current dice.
 * The list is empty unless the phase is `move`.
 */
export function getLegalMoves(state: GameState): LegalMove[] {
  if (state.phase !== 'move' || state.dice === null) return [];
  return legalMovesFor(state, state.turn, state.dice);
}

export function legalMovesFor(state: GameState, seat: number, dice: number): LegalMove[] {
  const spec = boardSpec(state.mode);
  const player = state.players[seat];
  if (!player) return [];
  const home = spec.home;
  const moves: LegalMove[] = [];

  for (let token = 0; token < player.tokens.length; token++) {
    const from = player.tokens[token];
    if (from === home) continue; // finished tokens never move again

    let to: number;
    if (from === -1) {
      if (state.rules.requireSixToEnter && dice !== 6) continue;
      to = 0;
    } else {
      to = from + dice;
      if (to > home) continue; // exact number required to finish
    }

    if (!canOccupy(state, spec, seat, token, from, to)) continue;

    const captures = from === -1 ? 0 : countCaptures(state, spec, seat, to);
    moves.push({
      token,
      from,
      to,
      captures,
      finishes: to === home,
      entersHomeColumn: to >= spec.ringSteps && to < home,
      toSafe: to < spec.ringSteps ? isSafeCell(spec, globalIndex(spec, seat, to)!) : true,
    });
  }
  return moves;
}

function canOccupy(
  state: GameState,
  spec: BoardSpec,
  seat: number,
  movingToken: number,
  from: number,
  to: number,
): boolean {
  // The centre home square is always available to your own finished tokens.
  if (to === spec.home) return true;

  const player = state.players[seat];
  const targetGlobal = to < spec.ringSteps ? globalIndex(spec, seat, to) : null;

  if (targetGlobal !== null) {
    let opponents = 0;
    for (const other of state.players) {
      if (other.seat === seat) continue;
      for (let t = 0; t < other.tokens.length; t++) {
        if (other.tokens[t] < 0 || other.tokens[t] >= spec.ringSteps) continue;
        if (globalIndex(spec, other.seat, other.tokens[t]) === targetGlobal) {
          opponents += 1;
        }
      }
    }
    if (state.rules.blockadeEnabled && opponents >= 2) return false;

    if (!state.rules.allowStacking) {
      for (let t = 0; t < player.tokens.length; t++) {
        if (t === movingToken) continue;
        const pos = player.tokens[t];
        if (pos < 0 || pos >= spec.ringSteps) continue;
        if (globalIndex(spec, seat, pos) === targetGlobal) return false;
      }
    }
    return true;
  }

  // Home column: private to the player, no captures are possible there.
  if (!state.rules.allowStacking) {
    for (let t = 0; t < player.tokens.length; t++) {
      if (t === movingToken) continue;
      if (player.tokens[t] === to) return false;
    }
  }
  return true;
}

function countCaptures(state: GameState, spec: BoardSpec, seat: number, to: number): number {
  if (to < 0 || to >= spec.ringSteps) return 0;
  const targetGlobal = globalIndex(spec, seat, to);
  if (targetGlobal === null) return 0;
  if (!state.rules.captureOnSafe && isSafeCell(spec, targetGlobal)) return 0;
  let count = 0;
  for (const other of state.players) {
    if (other.seat === seat) continue;
    for (const pos of other.tokens) {
      if (pos < 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) === targetGlobal) count += 1;
    }
  }
  return count;
}

function capturesAt(
  state: GameState,
  spec: BoardSpec,
  seat: number,
  to: number,
): Array<{ seat: number; token: number }> {
  if (to < 0 || to >= spec.ringSteps) return [];
  const targetGlobal = globalIndex(spec, seat, to);
  if (targetGlobal === null) return [];
  if (!state.rules.captureOnSafe && isSafeCell(spec, targetGlobal)) return [];
  const captured: Array<{ seat: number; token: number }> = [];
  for (const other of state.players) {
    if (other.seat === seat) continue;
    for (let t = 0; t < other.tokens.length; t++) {
      const pos = other.tokens[t];
      if (pos < 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) === targetGlobal) {
        captured.push({ seat: other.seat, token: t });
      }
    }
  }
  return captured;
}

/** Roll the dice for the current player. Server-side only. */
export function rollDice(state: GameState, playerId: string, rng: RandomFn): ActionResult {
  const player = assertTurn(state, playerId);
  if (state.phase !== 'roll') {
    throw new GameError('WRONG_PHASE', 'The dice has already been rolled');
  }

  const next = cloneState(state);
  const events: GameEvent[] = [];
  const value = diceFrom(rng);

  if (value === 6) next.sixStreak += 1;
  else next.sixStreak = 0;

  if (value === 6 && next.rules.threeSixesForfeit && next.sixStreak >= 3) {
    next.dice = null;
    next.sixStreak = 0;
    next.phase = 'roll';
    touch(next);
    events.push({ type: 'rolled', seat: player.seat, value, autoPass: true });
    events.push({ type: 'tripleSix', seat: player.seat });
    advanceTurn(next, events);
    return { state: next, events };
  }

  next.dice = value;
  next.phase = 'move';
  touch(next);
  events.push({ type: 'rolled', seat: player.seat, value, autoPass: false });

  if (legalMovesFor(next, player.seat, value).length === 0) {
    events[0] = { type: 'rolled', seat: player.seat, value, autoPass: true };
    next.dice = null;
    next.phase = 'roll';
    next.sixStreak = 0;
    advanceTurn(next, events);
  }

  return { state: next, events };
}

/** Apply a legal move. `token` is the index of the player's token (0..3). */
export function applyMove(state: GameState, playerId: string, token: number): ActionResult {
  const player = assertTurn(state, playerId);
  if (state.phase !== 'move' || state.dice === null) {
    throw new GameError('WRONG_PHASE', 'Roll the dice before moving');
  }
  const legal = getLegalMoves(state);
  if (!Number.isInteger(token) || token < 0 || token >= player.tokens.length) {
    throw new GameError('BAD_TOKEN', 'That token does not exist');
  }
  const move = legal.find((m) => m.token === token);
  if (!move) {
    throw new GameError('ILLEGAL_MOVE', 'That move is not legal');
  }

  const spec = boardSpec(state.mode);
  const next = cloneState(state);
  const events: GameEvent[] = [];
  const actingPlayer = next.players[next.turn];
  const dice = next.dice!;

  const captured = move.from === -1 ? [] : capturesAt(next, spec, actingPlayer.seat, move.to);
  for (const cap of captured) {
    next.players[cap.seat].tokens[cap.token] = -1;
  }

  actingPlayer.tokens[token] = move.to;
  const finishedToken = move.to === spec.home;
  syncFinished(next);
  touch(next);

  const toSafe =
    move.to < spec.ringSteps
      ? isSafeCell(spec, globalIndex(spec, actingPlayer.seat, move.to)!)
      : true;

  events.push({
    type: 'moved',
    seat: actingPlayer.seat,
    token,
    from: move.from,
    to: move.to,
    captured,
    finishedToken,
    toSafe,
  });

  let playerJustFinished = false;
  if (
    finishedToken &&
    finishedCount(actingPlayer, next.mode) === TOKENS_PER_PLAYER &&
    !next.rankings.includes(actingPlayer.id)
  ) {
    next.rankings.push(actingPlayer.id);
    playerJustFinished = true;
    events.push({
      type: 'playerFinished',
      seat: actingPlayer.seat,
      rank: next.rankings.length,
    });
  }

  const unfinished = next.players.filter((p) => finishedCount(p, next.mode) < TOKENS_PER_PLAYER);
  if (unfinished.length <= 1) {
    for (const p of unfinished) {
      if (!next.rankings.includes(p.id)) next.rankings.push(p.id);
    }
    // Safety: if everyone somehow finished, the missing entry is already in.
    for (const p of next.players) {
      if (!next.rankings.includes(p.id)) next.rankings.push(p.id);
    }
    next.phase = 'finished';
    next.dice = null;
    next.winnerId = next.rankings[0] ?? actingPlayer.id;
    touch(next);
    events.push({
      type: 'gameFinished',
      rankings: [...next.rankings],
      winnerId: next.winnerId,
    });
    return { state: next, events };
  }

  if (playerJustFinished) {
    advanceTurn(next, events);
    return { state: next, events };
  }

  const extra =
    (dice === 6 && next.rules.extraTurnOnSix) ||
    (captured.length > 0 && next.rules.extraTurnOnCapture) ||
    (finishedToken && next.rules.extraTurnOnFinish);

  if (extra) {
    next.phase = 'roll';
    next.dice = null;
    if (dice !== 6) next.sixStreak = 0;
    touch(next);
    events.push({ type: 'turn', seat: actingPlayer.seat, extra: true });
  } else {
    advanceTurn(next, events);
  }

  return { state: next, events };
}

function advanceTurn(state: GameState, events: GameEvent[]): void {
  const nextSeat = nextActiveSeat(state, state.turn);
  state.turn = nextSeat;
  state.phase = 'roll';
  state.dice = null;
  state.sixStreak = 0;
  touch(state);
  events.push({ type: 'turn', seat: nextSeat, extra: false });
}

/** Convenience helper used by tests and the AI. */
export function playerHasWon(state: GameState, playerId: string): boolean {
  return state.winnerId === playerId;
}

export function activePlayer(state: GameState): Player {
  return state.players[state.turn];
}

export function getPlayer(state: GameState, playerId: string): Player | undefined {
  return state.players.find((p) => p.id === playerId);
}

export function rankingsWithNames(state: GameState): Array<{ id: string; name: string; rank: number }> {
  return state.rankings.map((id, i) => ({
    id,
    name: getPlayer(state, id)?.name ?? 'Unknown',
    rank: i + 1,
  }));
}

/** Ensure a deserialised state is internally consistent before it is trusted. */
export function validateState(state: GameState): void {
  if (state.version !== 1) throw new Error('Unsupported state version');
  const spec = boardSpec(state.mode);
  if (state.players.length !== state.mode) throw new Error('Wrong player count');
  if (state.turn < 0 || state.turn >= state.players.length) throw new Error('Bad turn');
  const home = spec.home;
  for (const p of state.players) {
    if (p.tokens.length !== TOKENS_PER_PLAYER) throw new Error('Bad token count');
    if (p.tokens.some((t) => !Number.isInteger(t) || t < -1 || t > home)) {
      throw new Error('Bad token position');
    }
    p.finished = p.tokens.filter((t) => t === home).length;
  }
  if (state.phase === 'move' && state.dice === null) throw new Error('Move phase without dice');
}
