/**
 * Core domain types for the Ludo rules engine.
 *
 * The engine is deliberately free of I/O. It is a pure, serialisable state
 * machine so the same code can be used by the REST API, the Socket.IO gateway,
 * the AI and the automated test-suite. The Flutter client mirrors the rule
 * maths in Dart for offline games.
 */

export type GameMode = 4 | 6;
export type Difficulty = 'easy' | 'medium' | 'hard';
export type Phase = 'roll' | 'move' | 'finished';

export const TOKENS_PER_PLAYER = 4;

export interface RuleSet {
  /** A six is required to bring a token out of the yard. */
  requireSixToEnter: boolean;
  /** Rolling a six grants another roll. */
  extraTurnOnSix: boolean;
  /** Capturing an opponent grants another roll. */
  extraTurnOnCapture: boolean;
  /** Sending a token home grants another roll. */
  extraTurnOnFinish: boolean;
  /** Three sixes in a row forfeit the turn. */
  threeSixesForfeit: boolean;
  /** A token must land on the final home square with the exact number. */
  exactRollToFinish: boolean;
  /** Two tokens of the same player may share a square. */
  allowStacking: boolean;
  /** Two or more opponent tokens on a square form an impassable blockade. */
  blockadeEnabled: boolean;
  /** Landing on a safe square may capture opponents (non-standard). */
  captureOnSafe: boolean;
}

export const DEFAULT_RULES: RuleSet = {
  requireSixToEnter: true,
  extraTurnOnSix: true,
  extraTurnOnCapture: true,
  extraTurnOnFinish: true,
  threeSixesForfeit: true,
  exactRollToFinish: true,
  allowStacking: true,
  blockadeEnabled: false,
  captureOnSafe: false,
};

export interface BoardSpec {
  mode: GameMode;
  /** Number of shared track squares. */
  pathLength: number;
  /** Steps on the shared track before a token turns into its home column. */
  ringSteps: number;
  /** Number of private home-column squares (including the centre home). */
  homeColumnSize: number;
  /** Position value that represents "home". */
  home: number;
  /** Global track index at which each seat joins the track. */
  startOffsets: number[];
  /** Global track indices that are safe for every player. */
  safeCells: number[];
  colors: string[];
}

export interface PlayerInit {
  id: string;
  name: string;
  isAI?: boolean;
  difficulty?: Difficulty;
}

export interface Player {
  id: string;
  name: string;
  seat: number;
  isAI: boolean;
  difficulty: Difficulty;
  color: string;
  connected: boolean;
  /** -1 = yard, 0..home = progress along the player's own path. */
  tokens: number[];
  /** Number of tokens that have reached home. */
  finished: number;
}

export interface GameState {
  version: 1;
  id: string;
  mode: GameMode;
  rules: RuleSet;
  players: Player[];
  /** Index (seat) of the player whose turn it is. */
  turn: number;
  phase: Phase;
  dice: number | null;
  /** Consecutive sixes by the player currently rolling. */
  sixStreak: number;
  /** Player ids in the order they completed all four tokens. */
  rankings: string[];
  /** Sequence number, incremented every roll/move/turn transition. */
  seq: number;
  winnerId: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface LegalMove {
  token: number;
  from: number;
  to: number;
  captures: number;
  finishes: boolean;
  entersHomeColumn: boolean;
  toSafe: boolean;
}

export type GameEvent =
  | { type: 'rolled'; seat: number; value: number; autoPass: boolean }
  | { type: 'tripleSix'; seat: number }
  | {
      type: 'moved';
      seat: number;
      token: number;
      from: number;
      to: number;
      captured: Array<{ seat: number; token: number }>;
      finishedToken: boolean;
      toSafe: boolean;
    }
  | { type: 'turn'; seat: number; extra: boolean }
  | { type: 'playerFinished'; seat: number; rank: number }
  | { type: 'gameFinished'; rankings: string[]; winnerId: string };

export interface ActionResult {
  state: GameState;
  events: GameEvent[];
}

export type RandomFn = () => number;

export class GameError extends Error {
  constructor(
    public readonly code:
      | 'NOT_YOUR_TURN'
      | 'WRONG_PHASE'
      | 'ILLEGAL_MOVE'
      | 'GAME_OVER'
      | 'BAD_TOKEN',
    message: string,
  ) {
    super(message);
    this.name = 'GameError';
  }
}
