import type { BoardSpec, GameMode } from './types.js';

/**
 * Four-player board.
 *
 * 15x15 classic grid, 52 shared squares. Each seat joins the ring at an offset
 * of 13 and travels 51 ring squares before entering its six-square home
 * column. Safe squares are the four start squares plus the four star squares
 * eight steps after each start.
 */
const FOUR_PLAYER: BoardSpec = {
  mode: 4,
  pathLength: 52,
  ringSteps: 51,
  homeColumnSize: 6,
  home: 56,
  startOffsets: [0, 13, 26, 39],
  safeCells: [0, 8, 13, 21, 26, 34, 39, 47],
  colors: ['#356AC3', '#C0453B', '#2F855A', '#6B5BA8'],
};

/**
 * Dedicated six-player board.
 *
 * Hexagonal track with six arms, ten squares per side (60 shared squares).
 * Seats are spaced ten squares apart and travel 59 ring squares before
 * entering their own six-square home column. Safe squares are the six starts
 * plus one star square five steps after each start.
 *
 * This board is NOT a stretched four-player board: it has its own geometry,
 * safe cells, start spacing and movement maths.
 */
const SIX_PLAYER: BoardSpec = {
  mode: 6,
  pathLength: 60,
  ringSteps: 59,
  homeColumnSize: 6,
  home: 64,
  startOffsets: [0, 10, 20, 30, 40, 50],
  safeCells: [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55],
  colors: ['#356AC3', '#C0453B', '#2F855A', '#6B5BA8', '#C26A2B', '#2C7A7B'],
};

export function boardSpec(mode: GameMode): BoardSpec {
  if (mode === 4) return FOUR_PLAYER;
  if (mode === 6) return SIX_PLAYER;
  throw new Error(`Unsupported game mode: ${mode}`);
}

export function globalIndex(spec: BoardSpec, seat: number, pos: number): number | null {
  if (pos < 0 || pos >= spec.ringSteps) return null;
  return (spec.startOffsets[seat] + pos) % spec.pathLength;
}

export function isSafeCell(spec: BoardSpec, global: number): boolean {
  return spec.safeCells.includes(global);
}

export function isSafePosition(spec: BoardSpec, seat: number, pos: number): boolean {
  const g = globalIndex(spec, seat, pos);
  return g !== null && isSafeCell(spec, g);
}

/** Global track cell for a token, or null when in the yard / home column. */
export function tokenCell(spec: BoardSpec, seat: number, pos: number): number | null {
  return globalIndex(spec, seat, pos);
}
