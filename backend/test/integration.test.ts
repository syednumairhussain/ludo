import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import request from 'supertest';
import type { Express } from 'express';
import { inMemoryDb } from '../src/db/index.js';
import { GameService, noopRealtime } from '../src/realtime/game-service.js';
import { buildApp } from '../src/http/app.js';
import type { Db } from '../src/db/db.js';
import { createAccount, findUserByIdentifier } from '../src/services/users.js';
import { boardSpec } from '../src/engine/boards.js';
import type { GameState } from '../src/engine/types.js';

let db: Db;
let service: GameService;
let app: Express;

interface Session {
  token: string;
  refreshToken: string;
  userId: string;
  username: string;
}

const sessions: Record<string, Session> = {};

async function register(username: string, email = `${username}@example.com`): Promise<Session> {
  const res = await request(app)
    .post('/api/auth/register')
    .send({ username, email, password: 'Password123!', displayName: `${username} Player` })
    .expect(201);
  const session = {
    token: res.body.tokens.accessToken,
    refreshToken: res.body.tokens.refreshToken,
    userId: res.body.user.id,
    username,
  };
  sessions[username] = session;
  return session;
}

async function guest(label: string): Promise<Session> {
  const res = await request(app).post('/api/auth/guest').send({ displayName: label }).expect(201);
  return {
    token: res.body.tokens.accessToken,
    refreshToken: res.body.tokens.refreshToken,
    userId: res.body.user.id,
    username: res.body.user.username,
  };
}

beforeAll(async () => {
  db = await inMemoryDb();
  service = new GameService(db, noopRealtime, () => 0.9, { aiDelayMs: 5 });
  app = buildApp(db, service);
  await register('alice');
  await register('bob');
  await register('carol');
  await createAccount(db, {
    email: 'admin@ludo.test',
    username: 'admin',
    displayName: 'Administrator',
    password: 'AdminPass123!',
    role: 'admin',
  });
});

afterAll(async () => {
  await db.close();
});

describe('health and auth', () => {
  it('reports health', async () => {
    const res = await request(app).get('/health').expect(200);
    expect(res.body.status).toBe('ok');
  });

  it('registers, logs in and returns the profile', async () => {
    const res = await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'alice', password: 'Password123!' })
      .expect(200);
    expect(res.body.user.username).toBe('alice');
    expect(res.body.tokens.accessToken).toBeTruthy();

    const me = await request(app).get('/api/me').set('Authorization', `Bearer ${res.body.tokens.accessToken}`).expect(200);
    expect(me.body.user.displayName).toBe('alice Player');
    expect(me.body.settings.theme).toBe('system');
  });

  it('rejects duplicate accounts and bad credentials', async () => {
    await request(app)
      .post('/api/auth/register')
      .send({ username: 'alice', email: 'other@example.com', password: 'Password123!', displayName: 'Another Player' })
      .expect(409);
    await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'alice', password: 'wrong-password' })
      .expect(401);
    await request(app).get('/api/me').expect(401);
  });

  it('rotates refresh tokens and invalidates the old one', async () => {
    const res = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: sessions.alice.refreshToken })
      .expect(200);
    expect(res.body.tokens.refreshToken).not.toBe(sessions.alice.refreshToken);
    await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: sessions.alice.refreshToken })
      .expect(401);
    sessions.alice.refreshToken = res.body.tokens.refreshToken;
    sessions.alice.token = res.body.tokens.accessToken;
  });

  it('supports guest accounts', async () => {
    const g = await guest('Guest Tester');
    const me = await request(app).get('/api/me').set('Authorization', `Bearer ${g.token}`).expect(200);
    expect(me.body.user.isGuest).toBe(true);
  });

  it('updates settings', async () => {
    const res = await request(app)
      .put('/api/me/settings')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .send({ theme: 'dark', soundEnabled: false })
      .expect(200);
    expect(res.body.settings.theme).toBe('dark');
    expect(res.body.settings.soundEnabled).toBe(false);
  });

  it('refuses admin endpoints to normal players', async () => {
    await request(app)
      .get('/api/admin/overview')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .expect(403);
  });
});

describe('rooms and authoritative gameplay', () => {
  let roomId = '';
  let gameId = '';

  it('creates a room with AI seats', async () => {
    const res = await request(app)
      .post('/api/rooms')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .send({ mode: 4, visibility: 'private', fillWithBots: true, aiDifficulty: 'easy' })
      .expect(201);
    roomId = res.body.room.id;
    expect(res.body.room.seats).toHaveLength(4);
    expect(res.body.room.seats.filter((s: { isAI: boolean }) => s.isAI)).toHaveLength(3);
    expect(res.body.room.code).toMatch(/^[A-Z2-9]{6}$/);
  });

  it('rejects an unauthorized roll', async () => {
    const started = await service.startRoom(sessions.alice.userId, roomId);
    gameId = started.gameId;
    expect(started.state.players).toHaveLength(4);
    await expect(service.roll(sessions.bob.userId, gameId)).rejects.toMatchObject({ code: 'FORBIDDEN' });
  });

  it('only shows the live state to participants', async () => {
    const participant = await request(app)
      .get(`/api/games/${gameId}`)
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .expect(200);
    expect(participant.body.state).toBeTruthy();
    expect(participant.body.players).toHaveLength(4);

    const outsider = await request(app)
      .get(`/api/games/${gameId}`)
      .set('Authorization', `Bearer ${sessions.bob.token}`)
      .expect(200);
    expect(outsider.body.state).toBeNull();
  });

  it('rolls on the server and persists the action', async () => {
    const view = await service.roll(sessions.alice.userId, gameId);
    expect(view.state.dice).toBe(6);
    expect(view.legalMoves.length).toBeGreaterThan(0);
    const moves = await db.query('select * from moves where game_id = $1', [gameId]);
    expect(moves.rows.length).toBeGreaterThanOrEqual(1);
    const stored = await db.query<{ state: string | GameState }>('select state from games where id = $1', [gameId]);
    const state = typeof stored.rows[0].state === 'string' ? JSON.parse(stored.rows[0].state) : stored.rows[0].state;
    expect(state.dice).toBe(6);
  });

  it('applies a legal move and records a turn', async () => {
    const view = await service.move(sessions.alice.userId, gameId, 0);
    expect(view.state.players[0].tokens[0]).toBe(0);
    const turns = await db.query('select * from turns where game_id = $1', [gameId]);
    expect(turns.rows.length).toBeGreaterThanOrEqual(1);
  });

  it('serves live public rooms and block a second active game', async () => {
    const list = await request(app)
      .get('/api/rooms')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .expect(200);
    expect(Array.isArray(list.body.rooms)).toBe(true);
    await request(app)
      .post('/api/rooms')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .send({ mode: 4, visibility: 'public' })
      .expect(409);
  });
});

describe('game completion and statistics', () => {
  it('finalizes a game, writes results, stats and notifications', async () => {
    const roomRes = await request(app)
      .post('/api/rooms')
      .set('Authorization', `Bearer ${sessions.bob.token}`)
      .send({ mode: 4, visibility: 'private', fillWithBots: true, aiDifficulty: 'medium' })
      .expect(201);
    const roomId = roomRes.body.room.id;
    const started = await service.startRoom(sessions.bob.userId, roomId);

    // Move the human seat to the brink of victory. This is a test-only shortcut
    // into the same server-authoritative engine state.
    const runtime = (service as unknown as { rooms: Map<string, unknown> }).rooms.get(roomId) as {
      game: GameState;
    };
    const game = runtime.game;
    const home = boardSpec(4).home;
    game.turn = 0;
    game.phase = 'move';
    game.dice = 3;
    game.rankings = [];
    game.players[0].tokens = [home, home, home, home - 3];
    for (let i = 1; i < 4; i++) game.players[i].tokens = [home, home, home, home];

    const view = await service.move(sessions.bob.userId, started.gameId, 3);
    expect(view.state.phase).toBe('finished');
    expect(view.state.winnerId).toBe(game.players[0].id);

    const result = await db.query('select * from game_results where game_id = $1', [started.gameId]);
    expect(result.rows).toHaveLength(1);

    const profile = await db.query<{ games_played: number; games_won: number }>(
      'select games_played, games_won from profiles where user_id = $1',
      [sessions.bob.userId],
    );
    expect(Number(profile.rows[0].games_played)).toBe(1);
    expect(Number(profile.rows[0].games_won)).toBe(1);

    const players = await db.query('select result_rank from game_players where game_id = $1', [started.gameId]);
    expect(players.rows.map((p) => Number(p.result_rank)).sort()).toEqual([1, 2, 3, 4]);

    const room = await db.query<{ status: string }>('select status from rooms where id = $1', [roomId]);
    expect(room.rows[0].status).toBe('finished');

    const notes = await db.query('select * from notifications where user_id = $1', [sessions.bob.userId]);
    expect(notes.rows.length).toBeGreaterThanOrEqual(1);

    const history = await request(app)
      .get('/api/me/history')
      .set('Authorization', `Bearer ${sessions.bob.token}`)
      .expect(200);
    expect(history.body.games.length).toBeGreaterThanOrEqual(1);
    expect(history.body.games[0].rank).toBe(1);
  });

  it('builds leaderboards', async () => {
    const res = await request(app).get('/api/leaderboard?period=all').expect(200);
    expect(res.body.entries[0].username).toBe('bob');
    const weekly = await request(app).get('/api/leaderboard?period=weekly').expect(200);
    expect(weekly.body.entries.length).toBeGreaterThanOrEqual(1);
  });
});

describe('social and admin', () => {
  it('sends and accepts a friend request', async () => {
    const send = await request(app)
      .post('/api/friends/requests')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .send({ username: 'carol' })
      .expect(201);
    const id = send.body.id;
    await request(app)
      .post(`/api/friends/requests/${id}/accept`)
      .set('Authorization', `Bearer ${sessions.carol.token}`)
      .expect(200);
    const list = await request(app)
      .get('/api/friends')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .expect(200);
    expect(list.body.friends).toHaveLength(1);
  });

  it('creates and resolves a report', async () => {
    const report = await request(app)
      .post('/api/reports')
      .set('Authorization', `Bearer ${sessions.alice.token}`)
      .send({ reportedUserId: sessions.bob.userId, reason: 'abuse', details: 'Testing report flow' })
      .expect(201);

    const admin = await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'admin', password: 'AdminPass123!' })
      .expect(200);
    const adminToken = admin.body.tokens.accessToken;

    const overview = await request(app)
      .get('/api/admin/overview')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);
    expect(overview.body.totals.users).toBeGreaterThanOrEqual(4);

    await request(app)
      .patch(`/api/admin/reports/${report.body.id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ status: 'resolved' })
      .expect(200);

    const games = await request(app)
      .get('/api/admin/games')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);
    expect(games.body.games.length).toBeGreaterThanOrEqual(1);
  });

  it('bans and unbans a user', async () => {
    const admin = await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'admin', password: 'AdminPass123!' })
      .expect(200);
    const adminToken = admin.body.tokens.accessToken;
    const target = await findUserByIdentifier(db, 'carol');
    expect(target).toBeTruthy();

    await request(app)
      .patch(`/api/admin/users/${target!.id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ isBanned: true, banReason: 'Test ban' })
      .expect(200);

    await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'carol', password: 'Password123!' })
      .expect(403);

    await request(app)
      .patch(`/api/admin/users/${target!.id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ isBanned: false })
      .expect(200);
  });
});
