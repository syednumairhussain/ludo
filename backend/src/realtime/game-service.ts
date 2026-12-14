import { randomInt } from 'node:crypto';
import type { Db } from '../db/db.js';
import { newId, newRoomCode } from '../db/ids.js';
import { env } from '../config/env.js';
import { boardSpec } from '../engine/boards.js';
import { applyMove, createGame, getLegalMoves, rollDice } from '../engine/engine.js';
import { chooseAiMove } from '../engine/ai.js';
import type {
  Difficulty,
  GameEvent,
  GameMode,
  GameState,
  LegalMove,
  RandomFn,
} from '../engine/types.js';
import { AppError } from '../http/errors.js';
import { findUserById } from '../services/users.js';

export interface RoomSeatView {
  seat: number;
  userId: string | null;
  name: string;
  isAI: boolean;
  difficulty: Difficulty | null;
  ready: boolean;
  connected: boolean;
  color: string;
}

export interface RoomView {
  id: string;
  code: string;
  mode: GameMode;
  visibility: 'private' | 'public';
  status: 'waiting' | 'active' | 'finished' | 'closed';
  hostId: string;
  seats: RoomSeatView[];
  canStart: boolean;
  createdAt: string;
}

export interface GameView {
  gameId: string;
  room: RoomView;
  state: GameState;
  legalMoves: LegalMove[];
  board: ReturnType<typeof boardSpec>;
  events: GameEvent[];
  serverTime: string;
}

export interface Realtime {
  emitRoom(roomId: string, event: string, payload: unknown): void;
  emitUser(userId: string, event: string, payload: unknown): void;
  joinUserToRoom(userId: string, roomId: string): void;
  leaveUserFromRoom(userId: string, roomId: string): void;
}

export const noopRealtime: Realtime = {
  emitRoom: () => undefined,
  emitUser: () => undefined,
  joinUserToRoom: () => undefined,
  leaveUserFromRoom: () => undefined,
};

interface Seat {
  seat: number;
  userId: string | null;
  name: string;
  isAI: boolean;
  difficulty: Difficulty | null;
  ready: boolean;
  connected: boolean;
}

interface RuntimeRoom {
  id: string;
  code: string;
  mode: GameMode;
  visibility: 'private' | 'public';
  status: 'waiting' | 'active' | 'finished' | 'closed';
  hostId: string;
  createdAt: string;
  startedAt: string | null;
  seats: Array<Seat | null>;
  gameId: string | null;
  game: GameState | null;
  queue: Promise<unknown>;
  aiTimer: NodeJS.Timeout | null;
  aiRunning: boolean;
  finalized: boolean;
}

interface RoomRow {
  id: string;
  code: string;
  mode: number;
  visibility: 'private' | 'public';
  status: 'waiting' | 'active' | 'finished' | 'closed';
  host_id: string;
  created_at: string;
  started_at: string | null;
}

interface QueueEntry {
  userId: string;
  name: string;
}

const DIFFICULTIES: Difficulty[] = ['easy', 'medium', 'hard'];

export class GameService {
  private readonly rooms = new Map<string, RuntimeRoom>();
  private readonly runtimeByGame = new Map<string, RuntimeRoom>();
  private readonly queues = new Map<GameMode, QueueEntry[]>();
  private readonly queueTimers = new Map<GameMode, NodeJS.Timeout>();
  private readonly forfeitTimers = new Map<string, NodeJS.Timeout>();
  private readonly rng: RandomFn;
  private readonly aiDelayMs: number;
  private cleanupTimer: NodeJS.Timeout | null = null;

  constructor(
    private readonly db: Db,
    private readonly realtime: Realtime = noopRealtime,
    rng?: RandomFn,
    options?: { aiDelayMs?: number },
  ) {
    this.rng = rng ?? (() => randomInt(0, 6) / 6);
    this.aiDelayMs = options?.aiDelayMs ?? env.aiTurnDelayMs;
  }

  /** Rebuild waiting rooms and active games after a server restart. */
  async restore(): Promise<void> {
    const rooms = await this.db.query<RoomRow>(
      `select id, code, mode, visibility, status, host_id, created_at, started_at
       from rooms where status = 'waiting' and created_at > $1`,
      [new Date(Date.now() - env.roomIdleMinutes * 60_000).toISOString()],
    );
    for (const row of rooms.rows) {
      const seats = await this.db.query<{
        seat: number;
        user_id: string | null;
        name: string;
        is_ai: boolean;
        difficulty: string | null;
        ready: boolean;
      }>('select seat, user_id, name, is_ai, difficulty, ready from room_seats where room_id = $1 order by seat', [
        row.id,
      ]);
      const runtime = this.createRuntime(row);
      for (const seat of seats.rows) {
        runtime.seats[seat.seat] = {
          seat: seat.seat,
          userId: seat.user_id,
          name: seat.name,
          isAI: seat.is_ai,
          difficulty: (seat.difficulty as Difficulty) ?? null,
          ready: seat.ready,
          connected: Boolean(seat.is_ai),
        };
      }
      this.rooms.set(runtime.id, runtime);
    }

    const games = await this.db.query<{
      id: string;
      room_id: string | null;
      state: unknown;
      created_at: string;
      mode: number;
      visibility: 'private' | 'public';
      host_id: string;
      code: string;
    }>(
      `select g.id, g.room_id, g.state, g.created_at, g.mode, r.visibility, r.host_id, r.code
       from games g join rooms r on r.id = g.room_id
       where g.status = 'active'`,
    );
    for (const row of games.rows) {
      if (!row.room_id) continue;
      const players = await this.db.query<{
        seat: number;
        user_id: string | null;
        name: string;
        is_ai: boolean;
        difficulty: string | null;
        color: string;
      }>('select seat, user_id, name, is_ai, difficulty, color from game_players where game_id = $1 order by seat', [
        row.id,
      ]);
      const runtime: RuntimeRoom = {
        id: row.room_id,
        code: row.code,
        mode: row.mode as GameMode,
        visibility: row.visibility,
        status: 'active',
        hostId: row.host_id,
        createdAt: row.created_at,
        startedAt: row.created_at,
        seats: Array.from({ length: row.mode }, () => null),
        gameId: row.id,
        game: typeof row.state === 'string' ? (JSON.parse(row.state) as GameState) : (row.state as GameState),
        queue: Promise.resolve(),
        aiTimer: null,
        aiRunning: false,
        finalized: false,
      };
      for (const player of players.rows) {
        runtime.seats[player.seat] = {
          seat: player.seat,
          userId: player.user_id,
          name: player.name,
          isAI: player.is_ai,
          difficulty: (player.difficulty as Difficulty) ?? null,
          ready: true,
          connected: player.is_ai,
        };
      }
      this.rooms.set(runtime.id, runtime);
      this.runtimeByGame.set(row.id, runtime);
      this.scheduleAi(runtime);
    }
  }

  startCleanupLoop(): void {
    if (this.cleanupTimer) return;
    this.cleanupTimer = setInterval(() => {
      this.cleanup().catch((error) => console.error('Room cleanup failed', error));
    }, 60_000);
    this.cleanupTimer.unref?.();
  }

  async cleanup(): Promise<void> {
    const cutoff = Date.now() - env.roomIdleMinutes * 60_000;
    for (const room of this.rooms.values()) {
      if (room.status !== 'waiting') continue;
      if (new Date(room.createdAt).getTime() > cutoff) continue;
      await this.db.query(`update rooms set status = 'closed' where id = $1 and status = 'waiting'`, [room.id]);
      this.rooms.delete(room.id);
    }
    // Abandon games that have been inactive for a very long time.
    await this.db.query(
      `update games set status = 'abandoned' where status = 'active' and updated_at < now() - interval '12 hours'`,
    );
    await this.db.query(
      `update rooms set status = 'closed' where status = 'active' and started_at < now() - interval '12 hours'`,
    );
  }

  async createRoom(
    userId: string,
    opts: { mode: GameMode; visibility?: 'private' | 'public'; aiDifficulty?: Difficulty },
  ): Promise<RoomView> {
    await this.assertNoActiveGame(userId);
    await this.leaveWaitingRooms(userId);
    const user = await this.requireUser(userId);
    if (opts.mode !== 4 && opts.mode !== 6) throw new AppError(400, 'BAD_MODE', 'Mode must be 4 or 6');

    const code = await this.allocateCode();
    const id = newId();
    const createdAt = new Date().toISOString();
    await this.db.query(
      `insert into rooms (id, code, mode, visibility, host_id, max_players, created_at)
       values ($1, $2, $3, $4, $5, $6, now())`,
      [id, code, opts.mode, opts.visibility ?? 'private', userId, opts.mode],
    );
    const room: RuntimeRoom = {
      id,
      code,
      mode: opts.mode,
      visibility: opts.visibility ?? 'private',
      status: 'waiting',
      hostId: userId,
      createdAt,
      startedAt: null,
      seats: Array.from({ length: opts.mode }, () => null),
      gameId: null,
      game: null,
      queue: Promise.resolve(),
      aiTimer: null,
      aiRunning: false,
      finalized: false,
    };
    room.seats[0] = {
      seat: 0,
      userId,
      name: user.display_name,
      isAI: false,
      difficulty: null,
      ready: true,
      connected: true,
    };
    await this.saveSeat(room, room.seats[0]);
    this.rooms.set(id, room);
    this.realtime.joinUserToRoom(userId, id);
    const view = this.snapshot(room);
    this.realtime.emitRoom(id, 'room:update', { room: view });
    return view;
  }

  async joinRoom(userId: string, code: string): Promise<RoomView> {
    await this.assertNoActiveGame(userId);
    const user = await this.requireUser(userId);
    const room = await this.roomByCode(code);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'No room with that code');
    if (room.status !== 'waiting') throw new AppError(409, 'ROOM_UNAVAILABLE', 'This room has already started');
    if (room.seats.some((s) => s?.userId === userId)) {
      this.realtime.joinUserToRoom(userId, room.id);
      return this.snapshot(room);
    }
    await this.leaveWaitingRooms(userId);
    const seatIndex = room.seats.findIndex((s) => s === null);
    if (seatIndex === -1) throw new AppError(409, 'ROOM_FULL', 'This room is full');
    room.seats[seatIndex] = {
      seat: seatIndex,
      userId,
      name: user.display_name,
      isAI: false,
      difficulty: null,
      ready: false,
      connected: true,
    };
    await this.saveSeat(room, room.seats[seatIndex]!);
    this.realtime.joinUserToRoom(userId, room.id);
    const view = this.snapshot(room);
    this.realtime.emitRoom(room.id, 'room:update', { room: view });
    return view;
  }

  async joinByCode(userId: string, code: string): Promise<RoomView> {
    return this.joinRoom(userId, code);
  }

  async leaveRoom(userId: string): Promise<void> {
    for (const room of this.rooms.values()) {
      const seat = room.seats.find((s) => s?.userId === userId);
      if (!seat) continue;
      this.realtime.leaveUserFromRoom(userId, room.id);
      if (room.status === 'waiting') {
        await this.db.query('delete from room_seats where room_id = $1 and seat = $2', [room.id, seat.seat]);
        room.seats[seat.seat] = null;
        if (room.hostId === userId) {
          const nextHost = room.seats.find((s) => s && !s.isAI);
          if (!nextHost) {
            await this.db.query(`update rooms set status = 'closed' where id = $1`, [room.id]);
            this.rooms.delete(room.id);
            return;
          }
          room.hostId = nextHost.userId!;
          await this.db.query('update rooms set host_id = $1 where id = $2', [room.hostId, room.id]);
        }
        this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
        return;
      }
      seat.connected = false;
      this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
      return;
    }
  }

  async setReady(userId: string, ready: boolean): Promise<RoomView> {
    const room = await this.roomForWaitingUser(userId);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'You are not in a waiting room');
    const seat = room.seats.find((s) => s?.userId === userId);
    if (!seat || seat.isAI) throw new AppError(400, 'BAD_REQUEST', 'Seat not found');
    seat.ready = ready;
    await this.saveSeat(room, seat);
    const view = this.snapshot(room);
    this.realtime.emitRoom(room.id, 'room:update', { room: view });
    return view;
  }

  async addBot(userId: string, difficulty: Difficulty = 'medium'): Promise<RoomView> {
    if (!DIFFICULTIES.includes(difficulty)) throw new AppError(400, 'BAD_DIFFICULTY', 'Unknown difficulty');
    const room = await this.roomForWaitingUser(userId);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'You are not in a waiting room');
    this.assertHost(room, userId);
    const seatIndex = room.seats.findIndex((s) => s === null);
    if (seatIndex === -1) throw new AppError(409, 'ROOM_FULL', 'This room is full');
    const seat: Seat = {
      seat: seatIndex,
      userId: null,
      name: botName(seatIndex),
      isAI: true,
      difficulty,
      ready: true,
      connected: true,
    };
    room.seats[seatIndex] = seat;
    await this.saveSeat(room, seat);
    const view = this.snapshot(room);
    this.realtime.emitRoom(room.id, 'room:update', { room: view });
    return view;
  }

  async removeBot(userId: string, seatNumber: number): Promise<RoomView> {
    const room = await this.roomForWaitingUser(userId);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'You are not in a waiting room');
    this.assertHost(room, userId);
    const seat = room.seats[seatNumber];
    if (!seat || !seat.isAI) throw new AppError(400, 'BAD_REQUEST', 'That is not a bot seat');
    room.seats[seatNumber] = null;
    await this.db.query('delete from room_seats where room_id = $1 and seat = $2', [room.id, seatNumber]);
    const view = this.snapshot(room);
    this.realtime.emitRoom(room.id, 'room:update', { room: view });
    return view;
  }

  async startRoom(userId: string, roomId?: string): Promise<GameView> {
    const room = roomId
      ? this.rooms.get(roomId)
      : await this.roomForWaitingUser(userId);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'Room not found');
    this.assertHost(room, userId);
    if (room.status === 'active' && room.game) return this.gameView(room, []);
    if (room.status !== 'waiting') throw new AppError(409, 'ROOM_UNAVAILABLE', 'This room is not waiting');

    const humans = room.seats.filter((s): s is Seat => Boolean(s && !s.isAI));
    if (humans.some((s) => !s.ready)) {
      throw new AppError(409, 'NOT_READY', 'All players must be ready');
    }

    for (let i = 0; i < room.seats.length; i++) {
      if (!room.seats[i]) {
        const seat: Seat = {
          seat: i,
          userId: null,
          name: botName(i),
          isAI: true,
          difficulty: 'medium',
          ready: true,
          connected: true,
        };
        room.seats[i] = seat;
        await this.saveSeat(room, seat);
      }
    }

    const players = room.seats.map((seat) => {
      const s = seat!;
      return {
        id: s.isAI ? `ai:${room.id}:${s.seat}` : s.userId!,
        name: s.name,
        isAI: s.isAI,
        difficulty: (s.difficulty ?? 'medium') as Difficulty,
      };
    });
    const gameId = newId();
    const game = createGame({ id: gameId, mode: room.mode, players });
    room.game = game;
    room.gameId = gameId;
    room.status = 'active';
    room.startedAt = new Date().toISOString();
    room.finalized = false;

    await this.db.transaction(async (tx) => {
      await tx.query(
        `insert into games (id, room_id, mode, status, state, seq)
         values ($1, $2, $3, 'active', $4::jsonb, $5)`,
        [gameId, room.id, room.mode, JSON.stringify(game), game.seq],
      );
      for (const seat of room.seats) {
        const s = seat!;
        await tx.query(
          `insert into game_players (game_id, user_id, seat, name, is_ai, difficulty, color)
           values ($1, $2, $3, $4, $5, $6, $7)`,
          [gameId, s.userId, s.seat, s.name, s.isAI, s.difficulty, game.players[s.seat].color],
        );
      }
      await tx.query(
        `update rooms set status = 'active', started_at = now() where id = $1`,
        [room.id],
      );
    });

    for (const seat of room.seats) {
      if (seat?.userId) this.realtime.joinUserToRoom(seat.userId, room.id);
    }
    this.runtimeByGame.set(gameId, room);
    this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
    const view = this.gameView(room, [
      { type: 'turn', seat: game.turn, extra: false },
    ]);
    this.realtime.emitRoom(room.id, 'game:started', view);
    this.scheduleAi(room);
    return view;
  }

  async quickMatch(userId: string, mode: GameMode): Promise<{ waiting: number }> {
    await this.assertNoActiveGame(userId);
    const user = await this.requireUser(userId);
    await this.leaveWaitingRooms(userId);
    for (const [, queue] of this.queues) {
      const index = queue.findIndex((q) => q.userId === userId);
      if (index >= 0) queue.splice(index, 1);
    }
    const queue = this.queues.get(mode) ?? [];
    if (!queue.some((q) => q.userId === userId)) {
      queue.push({ userId, name: user.display_name });
    }
    this.queues.set(mode, queue);
    this.realtime.emitUser(userId, 'matchmaking:status', {
      mode,
      waiting: queue.length,
      aiFillSeconds: env.matchmakingAiFillSeconds,
    });
    if (queue.length >= 2) {
      await this.formMatch(mode, queue.splice(0, Math.min(queue.length, mode)));
      return { waiting: 0 };
    }
    this.ensureQueueTimer(mode);
    return { waiting: queue.length };
  }

  cancelQuickMatch(userId: string): void {
    for (const [mode, queue] of this.queues) {
      const index = queue.findIndex((q) => q.userId === userId);
      if (index >= 0) queue.splice(index, 1);
      if (queue.length === 0) {
        const timer = this.queueTimers.get(mode);
        if (timer) clearTimeout(timer);
        this.queueTimers.delete(mode);
      }
    }
    this.realtime.emitUser(userId, 'matchmaking:cancelled', {});
  }

  private ensureQueueTimer(mode: GameMode): void {
    if (this.queueTimers.has(mode)) return;
    const timer = setTimeout(() => {
      this.queueTimers.delete(mode);
      const queue = this.queues.get(mode) ?? [];
      if (queue.length === 0) return;
      const humans = queue.splice(0, Math.min(queue.length, mode));
      this.formMatch(mode, humans).catch((error) => {
        console.error('Matchmaking failed', error);
        for (const h of humans) this.realtime.emitUser(h.userId, 'game:error', { message: 'Matchmaking failed' });
      });
    }, env.matchmakingAiFillSeconds * 1000);
    timer.unref?.();
    this.queueTimers.set(mode, timer);
  }

  private async formMatch(mode: GameMode, humans: QueueEntry[]): Promise<void> {
    if (humans.length === 0) return;
    const host = humans[0];
    const room = await this.createRoom(host.userId, { mode, visibility: 'public' });
    for (const human of humans.slice(1)) {
      await this.joinRoom(human.userId, room.code);
      await this.setReady(human.userId, true);
    }
    await this.startRoom(host.userId, room.id);
    for (const human of humans) {
      this.realtime.emitUser(human.userId, 'matchmaking:matched', { roomId: room.id, code: room.code, mode });
    }
  }

  async roll(userId: string, gameId: string): Promise<GameView> {
    const room = this.requireActiveRoom(gameId, userId);
    return this.enqueue(room, async () => {
      const game = room.game!;
      this.assertHumanTurn(room, userId);
      const actor = game.players[game.turn];
      const result = rollDice(game, actor.id, this.rng);
      room.game = result.state;
      await this.persistAction(room, actor.seat, actor.isAI ? null : userId, 'roll', result.events, result.state.dice);
      this.emitGame(room, result.events);
      this.scheduleAi(room);
      return this.gameView(room, result.events);
    });
  }

  async move(userId: string, gameId: string, token: number): Promise<GameView> {
    const room = this.requireActiveRoom(gameId, userId);
    return this.enqueue(room, async () => {
      const game = room.game!;
      this.assertHumanTurn(room, userId);
      const actor = game.players[game.turn];
      const result = applyMove(game, actor.id, token);
      room.game = result.state;
      await this.persistAction(room, actor.seat, actor.isAI ? null : userId, 'move', result.events, game.dice);
      this.emitGame(room, result.events);
      if (result.state.phase === 'finished') {
        await this.finalize(room);
      } else {
        this.scheduleAi(room);
      }
      return this.gameView(room, result.events);
    });
  }

  /**
   * A player abandoning an active game hands their seat to the bot so the
   * remaining humans are never stuck waiting on an absent player. The seat
   * keeps its user id so statistics are still attributed correctly.
   */
  async resign(userId: string, gameId: string): Promise<GameView> {
    const room = this.runtimeByGame.get(gameId);
    if (!room || !room.game) throw new AppError(404, 'GAME_NOT_FOUND', 'Game not found');
    if (room.game.phase === 'finished') throw new AppError(409, 'GAME_OVER', 'This game has finished');
    return this.enqueue(room, async () => {
      const game = room.game!;
      const seat = room.seats.find((s) => s?.userId === userId);
      if (!seat) throw new AppError(403, 'FORBIDDEN', 'You are not a player in this game');
      if (seat.isAI) return this.gameView(room, []);
      seat.isAI = true;
      seat.difficulty = 'medium';
      seat.connected = false;
      const player = game.players[seat.seat];
      player.isAI = true;
      player.difficulty = 'medium';
      player.connected = false;
      await this.db.query(
        `update game_players set is_ai = true, difficulty = 'medium' where game_id = $1 and seat = $2`,
        [game.id, seat.seat],
      );
      await this.db.query(
        `update games set state = $1::jsonb, seq = $2, updated_at = now() where id = $3`,
        [JSON.stringify(game), game.seq, game.id],
      );
      this.emitGame(room, []);
      this.scheduleAi(room);
      return this.gameView(room, []);
    });
  }

  async invite(userId: string, code: string, username: string): Promise<void> {
    const room = await this.roomByCode(code);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'Room not found');
    if (room.status !== 'waiting') throw new AppError(409, 'ROOM_UNAVAILABLE', 'This room has already started');
    const inviter = await this.requireUser(userId);
    const target = await this.db.query<{ id: string; is_guest: boolean }>(
      'select id, is_guest from users where lower(username) = lower($1)',
      [username],
    );
    const invitee = target.rows[0];
    if (!invitee) throw new AppError(404, 'NOT_FOUND', 'No player with that username');
    if (invitee.id === userId) throw new AppError(400, 'BAD_REQUEST', 'You are already in this room');
    if (invitee.is_guest) throw new AppError(400, 'BAD_REQUEST', 'Guest players cannot be invited');
    await this.db.query(
      `insert into notifications (id, user_id, title, body, data)
       values ($1, $2, $3, $4, $5::jsonb)`,
      [
        newId(),
        invitee.id,
        'Room invitation',
        `${inviter.display_name} invited you to a ${room.mode}-player room`,
        JSON.stringify({ type: 'room_invite', code: room.code, roomId: room.id, mode: room.mode }),
      ],
    );
    this.realtime.emitUser(invitee.id, 'room:invite', {
      code: room.code,
      mode: room.mode,
      from: { id: userId, name: inviter.display_name },
    });
    this.realtime.emitUser(userId, 'room:invite-sent', { username });
  }

  async resume(userId: string): Promise<{ room: RoomView; game: GameView | null } | null> {
    let waiting: RuntimeRoom | null = null;
    let active: RuntimeRoom | null = null;
    for (const room of this.rooms.values()) {
      const seat = room.seats.find((s) => s?.userId === userId);
      if (!seat) continue;
      if (room.status === 'active') active = room;
      if (room.status === 'waiting') waiting = room;
    }
    const room = active ?? waiting;
    if (!room) return null;
    if (room.status === 'waiting') {
      return { room: this.snapshot(room), game: null };
    }
    return {
      room: this.snapshot(room),
      game: this.gameView(room, []),
    };
  }

  async setConnected(userId: string, connected: boolean): Promise<void> {
    const forfeit = this.forfeitTimers.get(userId);
    if (forfeit) {
      clearTimeout(forfeit);
      this.forfeitTimers.delete(userId);
    }
    for (const room of this.rooms.values()) {
      const seat = room.seats.find((s) => s?.userId === userId);
      if (!seat) continue;
      seat.connected = connected;
      if (!connected && room.status === 'active' && room.gameId && !seat.isAI) {
        // Give the player a grace period to reconnect before the bot takes over.
        const timer = setTimeout(() => {
          this.forfeitTimers.delete(userId);
          const current = this.rooms.get(room.id);
          if (!current || current.status !== 'active') return;
          const currentSeat = current.seats.find((s) => s?.userId === userId);
          if (!currentSeat || currentSeat.connected || currentSeat.isAI) return;
          void this.resign(userId, current.gameId!).catch((error) =>
            console.error('Auto-forfeit failed', error),
          );
        }, env.reconnectGraceSeconds * 1000);
        timer.unref?.();
        this.forfeitTimers.set(userId, timer);
      }
      this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
    }
  }

  async inviteByRoomId(userId: string, roomId: string): Promise<RoomView> {
    const room = this.rooms.get(roomId);
    if (!room) throw new AppError(404, 'ROOM_NOT_FOUND', 'Room not found');
    if (!room.seats.some((s) => s?.userId === userId)) throw new AppError(403, 'FORBIDDEN', 'Not in this room');
    return this.snapshot(room);
  }

  async publicRoomByCode(code: string): Promise<RoomView | null> {
    const room = await this.roomByCode(code);
    return room ? this.snapshot(room) : null;
  }

  async listPublicRooms(mode?: GameMode): Promise<RoomView[]> {
    return [...this.rooms.values()]
      .filter((r) => r.status === 'waiting' && r.visibility === 'public' && (!mode || r.mode === mode))
      .map((r) => this.snapshot(r));
  }

  private async finalize(room: RuntimeRoom): Promise<void> {
    if (room.finalized || !room.game) return;
    room.finalized = true;
    const game = room.game;
    room.status = 'finished';
    const finishedAt = new Date();
    const duration = room.startedAt
      ? Math.max(0, Math.round((finishedAt.getTime() - new Date(room.startedAt).getTime()) / 1000))
      : 0;

    await this.db.transaction(async (tx) => {
      await tx.query(
        `update games set status = 'finished', finished_at = now(), state = $1::jsonb, seq = $2, updated_at = now()
         where id = $3`,
        [JSON.stringify(game), game.seq, game.id],
      );
      await tx.query(
        `insert into game_results (game_id, mode, winner_id, rankings, player_count, duration_seconds, finished_at)
         values ($1, $2, $3, $4::jsonb, $5, $6, now())
         on conflict (game_id) do nothing`,
        [
          game.id,
          game.mode,
          game.winnerId,
          JSON.stringify(game.rankings),
          game.players.length,
          duration,
        ],
      );
      await tx.query(`update rooms set status = 'finished', finished_at = now() where id = $1`, [room.id]);

      for (const seat of room.seats) {
        if (!seat) continue;
        const player = game.players[seat.seat];
        const rank = game.rankings.indexOf(player.id) + 1;
        const captureRow = await tx.query<{ captures: number }>(
          'select captures from game_players where game_id = $1 and seat = $2',
          [game.id, seat.seat],
        );
        const captures = Number(captureRow.rows[0]?.captures ?? 0);
        await tx.query(
          `update game_players set result_rank = $1, tokens_home = $2
           where game_id = $3 and seat = $4`,
          [rank || null, player.finished, game.id, seat.seat],
        );
        if (!seat.userId) continue;
        const won = game.winnerId === player.id;
        const profile = await tx.query<{ current_streak: number; best_streak: number }>(
          'select current_streak, best_streak from profiles where user_id = $1',
          [seat.userId],
        );
        const streak = won ? Number(profile.rows[0]?.current_streak ?? 0) + 1 : 0;
        const best = Math.max(Number(profile.rows[0]?.best_streak ?? 0), streak);
        await tx.query(
          `update profiles set games_played = games_played + 1,
             games_won = games_won + $1,
             current_streak = $2,
             best_streak = $3,
             tokens_captured = tokens_captured + $4,
             updated_at = now()
           where user_id = $5`,
          [won ? 1 : 0, streak, best, captures, seat.userId],
        );
        await tx.query(
          `insert into notifications (id, user_id, title, body, data)
           values ($1, $2, $3, $4, $5::jsonb)`,
          [
            newId(),
            seat.userId,
            won ? 'Victory!' : 'Game finished',
            won ? `You won the ${game.mode}-player match` : `You finished #${rank} in a ${game.mode}-player match`,
            JSON.stringify({ type: 'game_result', gameId: game.id, rank, won }),
          ],
        );
      }
    });

    this.realtime.emitRoom(room.id, 'game:finished', {
      gameId: game.id,
      rankings: game.rankings,
      winnerId: game.winnerId,
      room: this.snapshot(room),
      state: game,
    });
    this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
  }

  private async persistAction(
    room: RuntimeRoom,
    seat: number,
    userId: string | null,
    type: 'roll' | 'move',
    events: GameEvent[],
    diceValue: number | null,
  ): Promise<void> {
    const game = room.game;
    if (!game) return;
    await this.db.query(
      `update games set state = $1::jsonb, seq = $2, updated_at = now() where id = $3`,
      [JSON.stringify(game), game.seq, game.id],
    );
    await this.db.query(
      `insert into moves (game_id, seq, seat, user_id, type, payload)
       values ($1, $2, $3, $4, $5, $6::jsonb)`,
      [game.id, game.seq, seat, userId, type, JSON.stringify({ events })],
    );

    const moved = events.find((e) => e.type === 'moved');
    const dice = diceValue;
    const captured = moved && moved.type === 'moved' ? moved.captured.length : 0;
    await this.db.query(
      `insert into turns (game_id, turn_number, seat, user_id, dice, token, from_pos, to_pos, captured)
       values ($1, $2, $3, $4, $5, $6, $7, $8, $9)
       on conflict (game_id, turn_number) do nothing`,
      [
        game.id,
        game.seq,
        seat,
        userId,
        dice,
        moved && moved.type === 'moved' ? moved.token : null,
        moved && moved.type === 'moved' ? moved.from : null,
        moved && moved.type === 'moved' ? moved.to : null,
        captured,
      ],
    );

    if (moved && moved.type === 'moved') {
      await this.db.query(
        `update game_players set captures = captures + $1, turns_taken = turns_taken + 1, tokens_home = $2
         where game_id = $3 and seat = $4`,
        [captured, game.players[seat].finished, game.id, seat],
      );
    }
  }

  private scheduleAi(room: RuntimeRoom): void {
    if (room.aiTimer) {
      clearTimeout(room.aiTimer);
      room.aiTimer = null;
    }
    if (room.status !== 'active' || !room.game || room.game.phase === 'finished') return;
    if (!room.game.players[room.game.turn]?.isAI) return;
    room.aiTimer = setTimeout(() => {
      void this.runAi(room).catch((error) => console.error('AI turn failed', error));
    }, this.aiDelayMs);
    room.aiTimer.unref?.();
  }

  private async runAi(room: RuntimeRoom): Promise<void> {
    if (room.aiRunning) return;
    room.aiRunning = true;
    try {
      for (let steps = 0; steps < 24; steps++) {
        if (room.status !== 'active' || !room.game || room.game.phase === 'finished') break;
        const current = room.game.players[room.game.turn];
        if (!current.isAI) break;
        await this.enqueue(room, async () => {
          const game = room.game!;
          if (game.phase === 'roll') {
            const result = rollDice(game, current.id, this.rng);
            room.game = result.state;
            await this.persistAction(room, current.seat, null, 'roll', result.events, result.state.dice);
            this.emitGame(room, result.events);
          } else if (game.phase === 'move') {
            const move = chooseAiMove(game, current.difficulty, this.rng);
            if (!move) {
              // Defensive: the engine guarantees a move exists after a roll
              // unless it auto-passed, so this should not normally happen.
              return;
            }
            const result = applyMove(game, current.id, move.token);
            room.game = result.state;
            await this.persistAction(room, current.seat, null, 'move', result.events, game.dice);
            this.emitGame(room, result.events);
            if (result.state.phase === 'finished') {
              await this.finalize(room);
            }
          }
        });
      }
    } finally {
      room.aiRunning = false;
      if (room.status === 'active') this.scheduleAi(room);
    }
  }

  private emitGame(room: RuntimeRoom, events: GameEvent[]): void {
    this.realtime.emitRoom(room.id, 'game:state', this.gameView(room, events));
  }

  private gameView(room: RuntimeRoom, events: GameEvent[]): GameView {
    const state = room.game!;
    return {
      gameId: state.id,
      room: this.snapshot(room),
      state,
      legalMoves: getLegalMoves(state),
      board: boardSpec(state.mode),
      events,
      serverTime: new Date().toISOString(),
    };
  }

  private snapshot(room: RuntimeRoom): RoomView {
    const spec = boardSpec(room.mode);
    const seats: RoomSeatView[] = room.seats
      .filter((s): s is Seat => Boolean(s))
      .map((s) => ({
        seat: s.seat,
        userId: s.userId,
        name: s.name,
        isAI: s.isAI,
        difficulty: s.difficulty,
        ready: s.ready,
        connected: s.connected,
        color: spec.colors[s.seat],
      }));
    const humans = seats.filter((s) => !s.isAI);
    return {
      id: room.id,
      code: room.code,
      mode: room.mode,
      visibility: room.visibility,
      status: room.status,
      hostId: room.hostId,
      seats,
      canStart:
        room.status === 'waiting' && humans.length > 0 && humans.every((s) => s.ready || s.userId === room.hostId),
      createdAt: room.createdAt,
    };
  }

  private requireActiveRoom(gameId: string, userId: string): RuntimeRoom {
    const room = this.runtimeByGame.get(gameId);
    if (!room || !room.game) throw new AppError(404, 'GAME_NOT_FOUND', 'Game not found');
    if (room.game.phase === 'finished') throw new AppError(409, 'GAME_OVER', 'This game has finished');
    const seat = room.seats.find((s) => s?.userId === userId);
    if (!seat) throw new AppError(403, 'FORBIDDEN', 'You are not a player in this game');
    return room;
  }

  private assertHumanTurn(room: RuntimeRoom, userId: string): void {
    const game = room.game!;
    const seat = room.seats[game.turn];
    if (!seat || seat.isAI || seat.userId !== userId) {
      throw new AppError(403, 'NOT_YOUR_TURN', 'It is not your turn');
    }
  }

  private assertHost(room: RuntimeRoom, userId: string): void {
    if (room.hostId !== userId) throw new AppError(403, 'FORBIDDEN', 'Only the host can do that');
  }

  private enqueue<T>(room: RuntimeRoom, fn: () => Promise<T>): Promise<T> {
    const run = room.queue.then(fn, fn);
    room.queue = run.then(
      () => undefined,
      () => undefined,
    );
    return run;
  }

  private async allocateCode(): Promise<string> {
    for (let attempt = 0; attempt < 20; attempt++) {
      const code = newRoomCode(6);
      const existing = await this.db.query('select 1 from rooms where code = $1', [code]);
      if (existing.rows.length === 0) return code;
    }
    throw new AppError(500, 'CODE_EXHAUSTED', 'Could not allocate a room code');
  }

  private async roomByCode(code: string): Promise<RuntimeRoom | null> {
    const normalized = code.trim().toUpperCase();
    for (const room of this.rooms.values()) {
      if (room.code === normalized) return room;
    }
    const row = await this.db.query<RoomRow>(
      `select id, code, mode, visibility, status, host_id, created_at, started_at
       from rooms where code = $1 and status = 'waiting'`,
      [normalized],
    );
    const dbRoom = row.rows[0];
    if (!dbRoom) return null;
    const seats = await this.db.query<{
      seat: number;
      user_id: string | null;
      name: string;
      is_ai: boolean;
      difficulty: string | null;
      ready: boolean;
    }>('select seat, user_id, name, is_ai, difficulty, ready from room_seats where room_id = $1', [dbRoom.id]);
    const runtime = this.createRuntime(dbRoom);
    for (const seat of seats.rows) {
      runtime.seats[seat.seat] = {
        seat: seat.seat,
        userId: seat.user_id,
        name: seat.name,
        isAI: seat.is_ai,
        difficulty: (seat.difficulty as Difficulty) ?? null,
        ready: seat.ready,
        connected: seat.is_ai,
      };
    }
    this.rooms.set(runtime.id, runtime);
    return runtime;
  }

  private createRuntime(row: RoomRow): RuntimeRoom {
    return {
      id: row.id,
      code: row.code,
      mode: row.mode as GameMode,
      visibility: row.visibility,
      status: row.status,
      hostId: row.host_id,
      createdAt: row.created_at,
      startedAt: row.started_at,
      seats: Array.from({ length: row.mode }, () => null),
      gameId: null,
      game: null,
      queue: Promise.resolve(),
      aiTimer: null,
      aiRunning: false,
      finalized: false,
    };
  }

  private async roomForWaitingUser(userId: string): Promise<RuntimeRoom | null> {
    for (const room of this.rooms.values()) {
      if (room.status === 'waiting' && room.seats.some((s) => s?.userId === userId)) return room;
    }
    return null;
  }

  private async leaveWaitingRooms(userId: string): Promise<void> {
    for (const room of [...this.rooms.values()]) {
      if (room.status !== 'waiting') continue;
      const seat = room.seats.find((s) => s?.userId === userId);
      if (!seat) continue;
      room.seats[seat.seat] = null;
      await this.db.query('delete from room_seats where room_id = $1 and seat = $2', [room.id, seat.seat]);
      if (room.hostId === userId) {
        const next = room.seats.find((s) => s && !s.isAI);
        if (next) {
          room.hostId = next.userId!;
          await this.db.query('update rooms set host_id = $1 where id = $2', [room.hostId, room.id]);
        }
      }
      this.realtime.emitRoom(room.id, 'room:update', { room: this.snapshot(room) });
    }
  }

  private async saveSeat(room: RuntimeRoom, seat: Seat): Promise<void> {
    await this.db.query(
      `insert into room_seats (room_id, seat, user_id, name, is_ai, difficulty, ready)
       values ($1, $2, $3, $4, $5, $6, $7)
       on conflict (room_id, seat) do update set
         user_id = excluded.user_id, name = excluded.name, is_ai = excluded.is_ai,
         difficulty = excluded.difficulty, ready = excluded.ready`,
      [room.id, seat.seat, seat.userId, seat.name, seat.isAI, seat.difficulty, seat.ready],
    );
  }

  private async requireUser(userId: string) {
    const user = await findUserById(this.db, userId);
    if (!user || user.is_banned) throw new AppError(403, 'ACCOUNT_UNAVAILABLE', 'Account unavailable');
    return user;
  }

  private async assertNoActiveGame(userId: string): Promise<void> {
    const active = await this.db.query<{ game_id: string; room_id: string | null }>(
      `select gp.game_id, g.room_id from game_players gp join games g on g.id = gp.game_id
       where gp.user_id = $1 and g.status = 'active' limit 1`,
      [userId],
    );
    if (active.rows[0]) {
      throw new AppError(409, 'SESSION_ACTIVE', 'You already have an active game', {
        gameId: active.rows[0].game_id,
        roomId: active.rows[0].room_id,
      });
    }
  }
}

function botName(seat: number): string {
  return `Bot ${seat + 1}`;
}
