import { describe, expect, it } from 'vitest';
import { boardSpec, globalIndex, isSafeCell } from '../src/engine/boards.js';
import { applyMove, createGame, getLegalMoves, rollDice, validateState } from '../src/engine/engine.js';
import { chooseAiMove } from '../src/engine/ai.js';
import type { GameMode, GameState } from '../src/engine/types.js';

const seq = (...values: number[]) => {
  let i = 0;
  return () => values[i++ % values.length];
};
const always = (v: number) => () => (v - 0.01) / 6; // floor(rng*6)+1 === v
const players = (n: number) =>
  Array.from({ length: n }, (_, i) => ({ id: `p${i}`, name: `Player ${i}` }));

function game(mode: GameMode = 4): GameState {
  return createGame({ id: 'game-1', mode, players: players(mode) });
}

function forceTurn(state: GameState, seat: number, dice: number | null, phase: 'roll' | 'move') {
  state.turn = seat;
  state.dice = dice;
  state.phase = phase;
  state.updatedAt = new Date().toISOString();
}

describe('board geometry', () => {
  it('defines independent four and six player boards', () => {
    const b4 = boardSpec(4);
    const b6 = boardSpec(6);
    expect(b4.pathLength).toBe(52);
    expect(b4.startOffsets).toEqual([0, 13, 26, 39]);
    expect(b4.home).toBe(56);
    expect(b6.pathLength).toBe(60);
    expect(b6.startOffsets).toEqual([0, 10, 20, 30, 40, 50]);
    expect(b6.home).toBe(64);
    expect(b6.safeCells).toHaveLength(12);
    expect(b6.home).not.toBe(b4.home);
  });

  it('maps relative positions to different global cells for six players', () => {
    const b6 = boardSpec(6);
    expect(globalIndex(b6, 0, 3)).toBe(3);
    expect(globalIndex(b6, 1, 3)).toBe(13);
    expect(globalIndex(b6, 5, 3)).toBe(53);
    expect(globalIndex(b6, 0, 59)).toBeNull();
  });

  it('marks the correct safe cells', () => {
    const b4 = boardSpec(4);
    expect(isSafeCell(b4, 8)).toBe(true);
    expect(isSafeCell(b4, 9)).toBe(false);
    const b6 = boardSpec(6);
    expect(isSafeCell(b6, 55)).toBe(true);
    expect(isSafeCell(b6, 56)).toBe(false);
  });
});

describe('game creation', () => {
  it('creates four-player and six-player games', () => {
    expect(game(4).players).toHaveLength(4);
    expect(game(6).players).toHaveLength(6);
    expect(game(4).players.map((p) => p.color)).toEqual(boardSpec(4).colors);
    expect(() => createGame({ id: 'x', mode: 4, players: players(6) })).toThrow();
    expect(() => createGame({ id: 'x', mode: 6, players: players(4) })).toThrow();
  });

  it('rejects duplicate player ids', () => {
    expect(() =>
      createGame({
        id: 'x',
        mode: 4,
        players: [
          { id: 'a', name: 'A' },
          { id: 'a', name: 'B' },
          { id: 'c', name: 'C' },
          { id: 'd', name: 'D' },
        ],
      }),
    ).toThrow(/unique/);
  });

  it('validates a serialised state', () => {
    const s = game(6);
    s.players[2].tokens = [0, 5, 10, -1];
    expect(() => validateState(s)).not.toThrow();
    s.players[2].tokens[0] = 99;
    expect(() => validateState(s)).toThrow(/token position/i);
  });
});

describe('rolling', () => {
  it('only lets the active player roll', () => {
    const s = game(4);
    expect(() => rollDice({ ...s, turn: 1 }, 'p0', always(6))).toThrow(/not your turn/i);
  });

  it('will not roll twice', () => {
    const s = game(4);
    const first = rollDice(s, 'p0', always(6));
    expect(() => rollDice(first.state, 'p0', always(3))).toThrow(/already been rolled/i);
  });

  it('requires a six to leave the yard', () => {
    const s = game(4);
    const result = rollDice(s, 'p0', always(4));
    expect(result.state.phase).toBe('roll');
    expect(getLegalMoves(result.state)).toHaveLength(0);
  });

  it('creates four release moves on a six', () => {
    const s = game(4);
    const result = rollDice(s, 'p0', always(6));
    expect(result.state.phase).toBe('move');
    const moves = getLegalMoves(result.state);
    expect(moves).toHaveLength(4);
    expect(moves.every((m) => m.from === -1 && m.to === 0)).toBe(true);
  });

  it('passes the turn when no move is possible', () => {
    const s = game(4);
    s.players[0].tokens = [56, 56, 56, 55];
    const result = rollDice(s, 'p0', always(5));
    expect(result.state.phase).toBe('roll');
    expect(result.state.turn).toBe(1);
    expect(result.events.some((e) => e.type === 'rolled' && e.autoPass)).toBe(true);
  });

  it('handles three consecutive sixes', () => {
    let s = game(4);
    let r = rollDice(s, 'p0', always(6));
    s = applyMove(r.state, 'p0', 0).state;
    r = rollDice(s, 'p0', always(6));
    s = applyMove(r.state, 'p0', 0).state;
    r = rollDice(s, 'p0', always(6));
    expect(r.state.turn).toBe(1);
    expect(r.state.sixStreak).toBe(0);
    expect(r.events.some((e) => e.type === 'tripleSix')).toBe(true);
  });

  it('keeps the turn after a six', () => {
    let s = game(4);
    const first = rollDice(s, 'p0', always(6));
    const second = applyMove(first.state, 'p0', 0);
    expect(second.state.turn).toBe(0);
    expect(second.state.phase).toBe('roll');
  });
});

describe('movement', () => {
  it('moves a released token and passes the turn on a non-six', () => {
    let s = game(4);
    s.players[0].tokens = [0, -1, -1, -1];
    forceTurn(s, 0, 3, 'move');
    const result = applyMove(s, 'p0', 0);
    expect(result.state.players[0].tokens[0]).toBe(3);
    expect(result.state.turn).toBe(1);
  });

  it('rejects moving the wrong token or without dice', () => {
    const s = game(4);
    forceTurn(s, 0, null, 'roll');
    expect(() => applyMove(s, 'p0', 0)).toThrow(/roll the dice/i);

    const s2 = game(4);
    s2.players[0].tokens = [0, -1, -1, -1];
    forceTurn(s2, 0, 3, 'move');
    expect(() => applyMove(s2, 'p0', 3)).toThrow(/not legal/i);
    expect(() => applyMove(s2, 'p0', 9)).toThrow(/does not exist/i);
  });

  it('captures opponents on open squares', () => {
    const s = game(4);
    s.players[0].tokens = [3, -1, -1, -1];
    s.players[1].tokens = [44, -1, -1, -1]; // seat 1, pos 44 -> global 5
    forceTurn(s, 0, 2, 'move');
    const result = applyMove(s, 'p0', 0);
    expect(result.state.players[0].tokens[0]).toBe(5);
    expect(result.state.players[1].tokens[0]).toBe(-1);
    expect(result.state.turn).toBe(0); // capture grants an extra turn
  });

  it('never captures on a safe square', () => {
    const s = game(4);
    s.players[0].tokens = [6, -1, -1, -1];
    s.players[1].tokens = [47, -1, -1, -1]; // seat 1, pos 47 -> global 8 (safe)
    forceTurn(s, 0, 2, 'move');
    const result = applyMove(s, 'p0', 0);
    expect(result.state.players[0].tokens[0]).toBe(8);
    expect(result.state.players[1].tokens[0]).toBe(47);
  });

  it('requires the exact number to finish', () => {
    const s = game(4);
    s.players[0].tokens = [50, 55, -1, -1];
    forceTurn(s, 0, 6, 'move');
    let moves = getLegalMoves(s);
    expect(moves.find((m) => m.token === 0)?.finishes).toBe(true);
    expect(moves.find((m) => m.token === 1)).toBeUndefined();

    s.players[0].tokens = [55, -1, -1, -1];
    forceTurn(s, 0, 2, 'move');
    moves = getLegalMoves(s);
    expect(moves).toHaveLength(0);
  });

  it('does not overshoot the home square', () => {
    const s = game(4);
    s.players[0].tokens = [54, 56, 56, 56];
    forceTurn(s, 0, 6, 'move');
    expect(getLegalMoves(s)).toHaveLength(0);
  });

  it('finishes a token and awards the ranking only when all four are home', () => {
    const s = game(4);
    s.players[0].tokens = [56, 56, 56, 53];
    forceTurn(s, 0, 3, 'move');
    const result = applyMove(s, 'p0', 3);
    expect(result.state.players[0].tokens[3]).toBe(56);
    expect(result.state.rankings).toEqual(['p0']);
    expect(result.state.phase).not.toBe('finished');
    expect(result.state.turn).toBe(1);
    expect(result.events.some((e) => e.type === 'playerFinished')).toBe(true);
  });

  it('finishes the game and ranks the remaining player', () => {
    const s = game(4);
    for (const p of s.players.slice(1)) p.tokens = [56, 56, 56, 56];
    s.rankings = ['p1', 'p2', 'p3'];
    s.players[0].tokens = [56, 56, 56, 53];
    forceTurn(s, 0, 3, 'move');
    const result = applyMove(s, 'p0', 3);
    expect(result.state.phase).toBe('finished');
    expect(result.state.rankings).toEqual(['p1', 'p2', 'p3', 'p0']);
    expect(result.state.winnerId).toBe('p1');
    expect(result.events.some((e) => e.type === 'gameFinished')).toBe(true);
    expect(() => rollDice(result.state, 'p1', always(1))).toThrow(/finished/i);
  });

  it('runs an independent six-player game to completion', () => {
    let s = game(6);
    // Give every seat one token close to home and play out the finish.
    s.players[0].tokens = [64, 64, 64, 61];
    s.players[1].tokens = [64, 64, 64, 61];
    s.players[2].tokens = [64, 64, 64, 61];
    s.players[3].tokens = [64, 64, 64, 61];
    s.players[4].tokens = [64, 64, 64, 61];
    s.players[5].tokens = [64, 64, 64, 61];
    forceTurn(s, 0, 3, 'move');
    s = applyMove(s, 'p0', 3).state;
    expect(s.rankings).toEqual(['p0']);
    expect(s.players[0].finished).toBe(4);
    expect(s.turn).toBe(1);
  });
});

describe('six-player engine', () => {
  it('uses the six-player start offsets and does not capture across arms', () => {
    const s = game(6);
    s.players[0].tokens = [15, -1, -1, -1];
    s.players[1].tokens = [44, -1, -1, -1];
    forceTurn(s, 0, 2, 'move');
    const result = applyMove(s, 'p0', 0);
    expect(result.state.players[0].tokens[0]).toBe(17);
    expect(result.state.players[1].tokens[0]).toBe(44);

    // The same relative position maps to a different global cell per seat.
    expect(globalIndex(boardSpec(6), 0, 17)).toBe(17);
    expect(globalIndex(boardSpec(6), 1, 17)).toBe(27);
    expect(globalIndex(boardSpec(6), 5, 17)).toBe(7);
  });

  it('captures multiple opponent tokens on an open cell', () => {
    const s = game(6);
    s.players[0].tokens = [48, -1, -1, -1]; // seat 0 pos 49 -> global 49
    s.players[3].tokens = [19, 19, -1, -1]; // seat 3 pos 19 -> global 49
    forceTurn(s, 0, 1, 'move');
    const result = applyMove(s, 'p0', 0);
    expect(result.state.players[0].tokens[0]).toBe(49);
    expect(result.state.players[3].tokens).toEqual([-1, -1, -1, -1]);
    expect(result.state.turn).toBe(0); // capture grants an extra turn
  });

  it('plays a full AI-only six-player game to a ranked finish', () => {
    let s = game(6);
    s.players.forEach((p) => {
      p.isAI = true;
      p.difficulty = 'hard';
    });
    const rng = mulberry32(42);
    let guard = 0;
    while (s.phase !== 'finished' && guard++ < 50000) {
      const rolled = rollDice(s, s.players[s.turn].id, rng);
      s = rolled.state;
      if (s.phase === 'move') {
        const move = chooseAiMove(s, 'hard', rng);
        expect(move).not.toBeNull();
        if (!move) break;
        s = applyMove(s, s.players[s.turn].id, move.token).state;
      }
      validateState(s);
    }
    expect(s.phase).toBe('finished');
    expect(s.rankings).toHaveLength(6);
    expect(new Set(s.rankings).size).toBe(6);
  });
});

describe('AI', () => {
  it('prefers a capture over releasing a new token', () => {
    const s = game(4);
    s.players[0].tokens = [10, -1, -1, -1];
    s.players[1].tokens = [3, -1, -1, -1]; // global 16
    forceTurn(s, 0, 6, 'move');
    const move = chooseAiMove(s, 'hard', () => 0.5);
    expect(move?.token).toBe(0);
    expect(move?.captures).toBe(1);
  });

  it('prefers finishing a token', () => {
    const s = game(4);
    s.players[0].tokens = [54, 20, -1, -1];
    forceTurn(s, 0, 2, 'move');
    const move = chooseAiMove(s, 'hard', () => 0.5);
    expect(move?.token).toBe(0);
    expect(move?.finishes).toBe(true);
  });

  it('never returns an illegal move at any difficulty', () => {
    for (const difficulty of ['easy', 'medium', 'hard'] as const) {
      const s = game(6);
      s.players[0].tokens = [0, 7, 20, -1];
      forceTurn(s, 0, 4, 'move');
      const legal = getLegalMoves(s);
      for (let i = 0; i < 100; i++) {
        const move = chooseAiMove(s, difficulty, mulberry32(i));
        expect(move).not.toBeNull();
        expect(legal.some((m) => m.token === move!.token)).toBe(true);
      }
    }
  });

  it('completes a four-player AI game', () => {
    let s = game(4);
    s.players.forEach((p) => {
      p.isAI = true;
      p.difficulty = 'medium';
    });
    const rng = mulberry32(7);
    let guard = 0;
    while (s.phase !== 'finished' && guard++ < 50000) {
      s = rollDice(s, s.players[s.turn].id, rng).state;
      if (s.phase === 'move') {
        const move = chooseAiMove(s, 'easy', rng);
        if (!move) break;
        s = applyMove(s, s.players[s.turn].id, move.token).state;
      }
    }
    expect(s.phase).toBe('finished');
    expect(s.rankings).toHaveLength(4);
    expect(s.winnerId).toBe(s.rankings[0]);
  });
});

function mulberry32(seed: number) {
  let a = seed >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
