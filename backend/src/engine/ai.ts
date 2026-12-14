import { boardSpec, globalIndex, isSafeCell } from './boards.js';
import { getLegalMoves } from './engine.js';
import type { GameState, LegalMove, RandomFn } from './types.js';

export type AiDifficulty = 'easy' | 'medium' | 'hard';

interface EvaluatedMove {
  move: LegalMove;
  score: number;
  signature: string;
}

/**
 * Rule-based Ludo AI.
 *
 * The AI only ever sees the same public game state as a human, only chooses
 * from the server-generated legal move list and never touches the dice. The
 * difficulty levels differ in evaluation depth and in how much random noise
 * is applied to the score, not in what moves are permitted.
 */
export function chooseAiMove(
  state: GameState,
  difficulty: AiDifficulty = 'medium',
  rng: RandomFn = Math.random,
): LegalMove | null {
  const moves = getLegalMoves(state);
  if (moves.length === 0) return null;
  const seat = state.turn;
  const spec = boardSpec(state.mode);

  const evaluated: EvaluatedMove[] = moves.map((move) => {
    const score = scoreMove(state, move, seat, difficulty, rng);
    return { move, score, signature: moveSignature(state, move, seat) };
  });

  // Collapse moves that produce the same board (e.g. four identical tokens in
  // the yard) so the AI does not overweight a duplicated option.
  const bestBySignature = new Map<string, EvaluatedMove>();
  for (const item of evaluated) {
    const existing = bestBySignature.get(item.signature);
    if (!existing || item.score > existing.score) bestBySignature.set(item.signature, item);
  }
  const candidates = [...bestBySignature.values()];

  if (difficulty === 'easy' && rng() < 0.35) {
    return candidates[Math.floor(rng() * candidates.length)].move;
  }

  candidates.sort((a, b) => b.score - a.score);
  return candidates[0].move;
}

function moveSignature(state: GameState, move: LegalMove, seat: number): string {
  const tokens = [...state.players[seat].tokens];
  tokens[move.token] = move.to;
  return tokens.slice().sort((a, b) => a - b).join(',');
}

function scoreMove(
  state: GameState,
  move: LegalMove,
  seat: number,
  difficulty: AiDifficulty,
  rng: RandomFn,
): number {
  const spec = boardSpec(state.mode);
  const player = state.players[seat];
  const tokensOnTrack = player.tokens.filter((t) => t >= 0 && t < spec.home).length;
  const progress = move.from < 0 ? 0 : move.to - move.from;

  let score = 0;

  // Primary objectives shared by every difficulty.
  score += move.captures * (difficulty === 'easy' ? 45 : difficulty === 'medium' ? 85 : 110);
  if (move.captures > 0) score += 15; // tempo value of sending someone back
  if (move.finishes) {
    score += difficulty === 'easy' ? 70 : difficulty === 'medium' ? 130 : 170;
  }
  if (move.entersHomeColumn) score += 30;
  if (move.from === -1) {
    score += tokensOnTrack <= 1 ? 55 : 30;
  }
  if (move.toSafe) score += difficulty === 'easy' ? 4 : 18;
  score += progress * (difficulty === 'easy' ? 2 : 4);

  // Prefer the token closest to home once it can move safely.
  score += move.to * 0.6;

  if (difficulty === 'easy') {
    score += rng() * 35;
    return score;
  }

  const dangerBefore = move.from >= 0 ? countThreats(state, seat, move.from) : 0;
  const dangerAfter = countThreats(state, seat, move.to);
  const riskChange = dangerBefore - dangerAfter;

  if (difficulty === 'medium') {
    score += riskChange * 12 - dangerAfter * 10;
    score += (rng() - 0.5) * 12;
    return score;
  }

  // Hard: weighted threat model. A single die value out of six creates a
  // capture chance; a double threat is far worse than two single threats
  // because it usually means the token cannot be saved by luck alone.
  score += riskChange * 26;
  score -= dangerAfter * (dangerAfter >= 2 ? 55 : 30);
  if (move.toSafe) score += 12;

  // Keep a spare token in the yard when several are already exposed: it gives
  // a safe release option on the next six.
  if (move.from === -1 && tokensOnTrack >= 2) score -= 15;

  // Capturing the opponent's most advanced token is more valuable than
  // capturing a token that just left the yard.
  if (move.captures > 0) score += capturedProgress(state, seat, move.to) * 1.5;

  // Avoid blocking our own future entry: if the destination is our start and
  // we still have tokens in the yard, a stack there is slightly less useful.
  if (move.to === 0 && player.tokens.includes(-1)) score -= 3;

  score += (rng() - 0.5) * 3;
  return score;
}

function countThreats(state: GameState, seat: number, pos: number): number {
  const spec = boardSpec(state.mode);
  if (pos < 0 || pos >= spec.ringSteps) return 0;
  const target = globalIndex(spec, seat, pos);
  if (target === null) return 0;
  if (isSafeCell(spec, target)) return 0;

  let threats = 0;
  for (const other of state.players) {
    if (other.seat === seat) continue;
    for (const oppPos of other.tokens) {
      if (oppPos < 0 || oppPos >= spec.ringSteps) continue;
      const oppGlobal = globalIndex(spec, other.seat, oppPos);
      if (oppGlobal === null) continue;
      const distance = (target - oppGlobal + spec.pathLength) % spec.pathLength;
      if (distance >= 1 && distance <= 6 && oppPos + distance < spec.ringSteps) {
        threats += 1;
      }
    }
  }
  return threats;
}

function capturedProgress(state: GameState, seat: number, to: number): number {
  const spec = boardSpec(state.mode);
  if (to < 0 || to >= spec.ringSteps) return 0;
  const target = globalIndex(spec, seat, to);
  if (target === null) return 0;
  let progress = 0;
  for (const other of state.players) {
    if (other.seat === seat) continue;
    for (const pos of other.tokens) {
      if (pos <= 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) === target) progress += pos;
    }
  }
  return progress;
}
