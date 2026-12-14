import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createServer, type Server as HttpServer } from 'node:http';
import { AddressInfo } from 'node:net';
import { io as clientIo, type Socket } from 'socket.io-client';
import request from 'supertest';
import { inMemoryDb } from '../src/db/index.js';
import { buildApp } from '../src/http/app.js';
import { attachRealtime, type RealtimeLayer } from '../src/realtime/gateway.js';
import type { Db } from '../src/db/db.js';

let db: Db;
let httpServer: HttpServer;
let realtime: RealtimeLayer;
let baseUrl: string;

interface Account {
  token: string;
  userId: string;
  username: string;
}

const alice: Account = { token: '', userId: '', username: 'alice' };
const bob: Account = { token: '', userId: '', username: 'bob' };

function connect(account: Account): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = clientIo(baseUrl, {
      transports: ['websocket'],
      auth: { token: account.token },
      reconnection: false,
    });
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    socket.once('connection:ready', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.once('connect_error', (error) => {
      clearTimeout(timer);
      reject(error);
    });
  });
}

function emit<T>(socket: Socket, event: string, payload: unknown = {}): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`${event} ack timeout`)), 5000);
    socket.emit(event, payload, (response: { ok: boolean; data?: T; error?: { code: string; message: string } }) => {
      clearTimeout(timer);
      if (response?.ok) resolve(response.data as T);
      else reject(Object.assign(new Error(response?.error?.message ?? 'failed'), { code: response?.error?.code }));
    });
  });
}

function waitFor<T>(socket: Socket, event: string): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`${event} timeout`)), 6000);
    socket.once(event, (payload: T) => {
      clearTimeout(timer);
      resolve(payload);
    });
  });
}

async function register(username: string): Promise<Account> {
  const res = await request(baseUrl)
    .post('/api/auth/register')
    .send({
      username,
      email: `${username}@example.com`,
      password: 'Password123!',
      displayName: `${username} Player`,
    })
    .expect(201);
  return { token: res.body.tokens.accessToken, userId: res.body.user.id, username };
}

beforeAll(async () => {
  db = await inMemoryDb();
  httpServer = createServer();
  realtime = await attachRealtime(httpServer, db, { aiDelayMs: 5 });
  httpServer.on('request', buildApp(db, realtime.service));
  await new Promise<void>((resolve) => httpServer.listen(0, resolve));
  const address = httpServer.address() as AddressInfo;
  baseUrl = `http://127.0.0.1:${address.port}`;
  Object.assign(alice, await register('alice'));
  Object.assign(bob, await register('bob'));
});

afterAll(async () => {
  realtime.io.close();
  await new Promise<void>((resolve) => httpServer.close(() => resolve()));
  await db.close();
});

describe('socket authentication', () => {
  it('rejects sockets without a valid token', async () => {
    const socket = clientIo(baseUrl, { transports: ['websocket'], auth: {}, reconnection: false });
    const error = await new Promise<Error>((resolve) => socket.once('connect_error', resolve));
    expect(error.message).toBeTruthy();
    socket.close();
  });

  it('greets an authenticated player', async () => {
    const socket = await connect(alice);
    expect(socket.connected).toBe(true);
    socket.close();
  });
});

describe('private room lifecycle over sockets', () => {
  it('creates a room, joins with a code, and starts a game', async () => {
    const a = await connect(alice);
    const b = await connect(bob);

    const created = await emit<{ id: string; code: string; mode: number }>(a, 'room:create', {
      mode: 4,
      visibility: 'private',
    });
    expect(created.code).toMatch(/^[A-Z2-9]{6}$/);

    const roomUpdate = waitFor<{ room: { seats: unknown[] } }>(a, 'room:update');
    const joined = await emit<{ id: string }>(b, 'room:join', { code: created.code });
    expect(joined.id).toBe(created.id);
    await roomUpdate;

    await emit(b, 'room:ready', { ready: true });

    const started = waitFor<{ gameId: string; state: { players: unknown[] } }>(b, 'game:started');
    const startedView = await emit<{ gameId: string; state: { players: unknown[] } }>(a, 'room:start', {
      roomId: created.id,
    });
    const broadcast = await started;
    expect(broadcast.gameId).toBe(startedView.gameId);
    expect(startedView.state.players).toHaveLength(4);

    // The server fills empty seats with bots and plays them automatically.
    // The human seat must roll on its own turn.
    const rolled = await emit<{
      state: { seq: number };
      events: Array<{ type: string; value?: number }>;
    }>(a, 'game:roll', { gameId: startedView.gameId });
    const rollEvent = rolled.events.find((e) => e.type === 'rolled');
    expect(rollEvent?.value).toBeGreaterThanOrEqual(1);
    expect(rollEvent?.value).toBeLessThanOrEqual(6);
    expect(rolled.state.seq).toBeGreaterThanOrEqual(1);

    // Server-side log keeps the authoritative dice value.
    const moves = await db.query<{ type: string }>('select type from moves where game_id = $1', [
      startedView.gameId,
    ]);
    expect(moves.rows.some((m) => m.type === 'roll')).toBe(true);

    a.close();
    b.close();
    await new Promise((resolve) => setTimeout(resolve, 30));
  });

  it('resumes an active game after reconnecting', async () => {
    const a = await connect(alice);
    a.close();
    await new Promise((resolve) => setTimeout(resolve, 30));

    const resumed = await new Promise<{ room: { id: string }; game: { gameId: string } | null }>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('resume timeout')), 5000);
      const socket = clientIo(baseUrl, {
        transports: ['websocket'],
        auth: { token: alice.token },
        reconnection: false,
      });
      socket.once('session:resume', (payload: { room: { id: string }; game: { gameId: string } | null }) => {
        clearTimeout(timer);
        socket.close();
        resolve(payload);
      });
    });
    expect(resumed.game).toBeTruthy();
  });
});

describe('matchmaking', () => {
  it('matches two quick-play players and fills the rest with bots', async () => {
    // Reset any lingering rooms by finishing state scoped to new accounts.
    const carol = await register('carol');
    const dave = await register('dave');
    const c = await connect(carol);
    const d = await connect(dave);

    const cMatched = waitFor<{ roomId: string; mode: number }>(c, 'matchmaking:matched');
    const dMatched = waitFor<{ roomId: string }>(d, 'matchmaking:matched');
    await emit(c, 'matchmaking:join', { mode: 4 });
    await emit(d, 'matchmaking:join', { mode: 4 });

    const [cm, dm] = await Promise.all([cMatched, dMatched]);
    expect(cm.roomId).toBe(dm.roomId);
    expect(cm.mode).toBe(4);

    c.close();
    d.close();
  });
});
