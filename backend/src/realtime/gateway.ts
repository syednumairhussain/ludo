import type { Server as HttpServer } from 'node:http';
import { Server } from 'socket.io';
import { z } from 'zod';
import type { Db } from '../db/db.js';
import { verifyAccessToken } from '../auth/tokens.js';
import { findUserById } from '../services/users.js';
import { env } from '../config/env.js';
import { AppError } from '../http/errors.js';
import type { Difficulty, GameMode } from '../engine/types.js';
import { GameService, type Realtime } from './game-service.js';

class SocketRealtime implements Realtime {
  constructor(private readonly io: Server) {}

  emitRoom(roomId: string, event: string, payload: unknown): void {
    this.io.to(`room:${roomId}`).emit(event, payload);
  }

  emitUser(userId: string, event: string, payload: unknown): void {
    this.io.to(`user:${userId}`).emit(event, payload);
  }

  joinUserToRoom(userId: string, roomId: string): void {
    this.io.in(`user:${userId}`).socketsJoin(`room:${roomId}`);
  }

  leaveUserFromRoom(userId: string, roomId: string): void {
    this.io.in(`user:${userId}`).socketsLeave(`room:${roomId}`);
  }
}

const createRoomSchema = z.object({
  mode: z.union([z.literal(4), z.literal(6)]),
  visibility: z.enum(['private', 'public']).default('private'),
  fillWithBots: z.boolean().default(false),
  aiDifficulty: z.enum(['easy', 'medium', 'hard']).default('medium'),
});

const codeSchema = z.object({ code: z.string().trim().length(6) });
const readySchema = z.object({ ready: z.boolean() });
const botSchema = z.object({ difficulty: z.enum(['easy', 'medium', 'hard']).default('medium') });
const gameIdSchema = z.object({ gameId: z.string().min(1) });
const moveSchema = z.object({ gameId: z.string().min(1), token: z.number().int().min(0).max(3) });
const matchSchema = z.object({ mode: z.union([z.literal(4), z.literal(6)]) });
const inviteSchema = z.object({ code: z.string().trim().length(6), username: z.string().trim().min(3).max(20) });

type Ack = ((response: unknown) => void) | undefined;

function errorResponse(error: unknown) {
  if (error instanceof AppError) {
    return { code: error.code, message: error.message, details: error.details };
  }
  console.error('Socket handler error', error);
  return { code: 'INTERNAL', message: 'Something went wrong, please try again' };
}

export interface RealtimeLayer {
  io: Server;
  service: GameService;
}

export async function attachRealtime(
  httpServer: HttpServer,
  db: Db,
  options?: { aiDelayMs?: number },
): Promise<RealtimeLayer> {
  const io = new Server(httpServer, {
    path: '/socket.io',
    cors: {
      origin: env.corsOrigins.includes('*') ? true : env.corsOrigins,
      methods: ['GET', 'POST'],
    },
    pingInterval: 20_000,
    pingTimeout: 25_000,
    maxHttpBufferSize: 1e6,
  });

  const realtime = new SocketRealtime(io);
  const service = new GameService(db, realtime, undefined, options);
  await service.restore();
  service.startCleanupLoop();

  const socketsPerUser = new Map<string, number>();

  io.use(async (socket, next) => {
    try {
      const raw =
        (socket.handshake.auth?.token as string | undefined) ||
        (typeof socket.handshake.headers.authorization === 'string' &&
        socket.handshake.headers.authorization.startsWith('Bearer ')
          ? socket.handshake.headers.authorization.slice(7)
          : undefined);
      if (!raw) throw new Error('Missing token');
      const claims = verifyAccessToken(raw);
      const user = await findUserById(db, claims.sub);
      if (!user) throw new Error('Account not found');
      if (user.is_banned) throw new Error('Account suspended');
      socket.data.user = { id: user.id, name: user.display_name, role: user.role };
      next();
    } catch {
      next(new Error('unauthorized'));
    }
  });

  io.on('connection', (socket) => {
    const user = socket.data.user as { id: string; name: string; role: string };
    socket.join(`user:${user.id}`);
    const count = (socketsPerUser.get(user.id) ?? 0) + 1;
    socketsPerUser.set(user.id, count);
    void service.setConnected(user.id, true);

    socket.emit('connection:ready', {
      userId: user.id,
      name: user.name,
      serverTime: new Date().toISOString(),
    });

    void service
      .resume(user.id)
      .then((resume) => {
        if (resume) socket.emit('session:resume', resume);
      })
      .catch((error) => console.error('Resume failed', error));

    const windowStart = { at: Date.now(), count: 0 };
    const allow = (): boolean => {
      if (Date.now() - windowStart.at > 10_000) {
        windowStart.at = Date.now();
        windowStart.count = 0;
      }
      windowStart.count += 1;
      return windowStart.count <= 80;
    };

    const handler = <T>(
      fn: (payload: T) => Promise<unknown> | unknown,
      schema?: z.ZodTypeAny,
    ) => {
      return async (payload: unknown, ack?: Ack) => {
        if (!allow()) {
          const error = { code: 'RATE_LIMITED', message: 'Too many actions, slow down' };
          ack?.({ ok: false, error });
          socket.emit('game:error', error);
          return;
        }
        try {
          let parsed = payload as T;
          if (schema) {
            const result = schema.safeParse(payload ?? {});
            if (!result.success) {
              throw new AppError(
                422,
                'VALIDATION_ERROR',
                'Invalid request',
                result.error.issues.map((issue) => ({ path: issue.path.join('.'), message: issue.message })),
              );
            }
            parsed = result.data as T;
          }
          const data = await fn(parsed);
          ack?.({ ok: true, data });
        } catch (error) {
          const response = errorResponse(error);
          ack?.({ ok: false, error: response });
          socket.emit('game:error', response);
        }
      };
    };

    socket.on(
      'room:create',
      handler(async (payload: z.infer<typeof createRoomSchema>) => {
        let room = await service.createRoom(user.id, {
          mode: payload.mode as GameMode,
          visibility: payload.visibility,
          aiDifficulty: payload.aiDifficulty as Difficulty,
        });
        if (payload.fillWithBots) {
          // Pre-fill bots for a "play with AI" room; the host can add more.
          const bots = payload.mode - 1;
          for (let i = 0; i < bots; i++) {
            room = await service.addBot(user.id, payload.aiDifficulty as Difficulty);
          }
        }
        return room;
      }, createRoomSchema),
    );

    socket.on(
      'room:join',
      handler((payload: z.infer<typeof codeSchema>) => service.joinByCode(user.id, payload.code), codeSchema),
    );

    socket.on(
      'room:leave',
      handler(() => service.leaveRoom(user.id)),
    );

    socket.on(
      'room:ready',
      handler((payload: z.infer<typeof readySchema>) => service.setReady(user.id, payload.ready), readySchema),
    );

    socket.on(
      'room:add-bot',
      handler((payload: z.infer<typeof botSchema>) => service.addBot(user.id, payload.difficulty), botSchema),
    );

    socket.on(
      'room:remove-bot',
      handler((payload: { seat: number }) => service.removeBot(user.id, payload.seat), z.object({ seat: z.number().int().min(0).max(5) })),
    );

    socket.on(
      'room:start',
      handler((payload: { roomId?: string }) => service.startRoom(user.id, payload?.roomId), z.object({ roomId: z.string().optional() })),
    );

    socket.on(
      'room:invite',
      handler((payload: z.infer<typeof inviteSchema>) => service.invite(user.id, payload.code, payload.username), inviteSchema),
    );

    socket.on(
      'rooms:list',
      handler(async (payload: { mode?: GameMode }) => ({
        rooms: await service.listPublicRooms(payload?.mode),
      }), z.object({ mode: z.union([z.literal(4), z.literal(6)]).optional() })),
    );

    socket.on(
      'matchmaking:join',
      handler((payload: z.infer<typeof matchSchema>) => service.quickMatch(user.id, payload.mode as GameMode), matchSchema),
    );

    socket.on(
      'matchmaking:leave',
      handler(() => {
        service.cancelQuickMatch(user.id);
        return { cancelled: true };
      }),
    );

    socket.on(
      'game:roll',
      handler((payload: z.infer<typeof gameIdSchema>) => service.roll(user.id, payload.gameId), gameIdSchema),
    );

    socket.on(
      'game:move',
      handler(
        (payload: z.infer<typeof moveSchema>) => service.move(user.id, payload.gameId, payload.token),
        moveSchema,
      ),
    );

    socket.on(
      'game:resume',
      handler(async () => (await service.resume(user.id)) ?? {}),
    );

    socket.on(
      'game:resign',
      handler((payload: z.infer<typeof gameIdSchema>) => service.resign(user.id, payload.gameId), gameIdSchema),
    );

    socket.on('disconnect', () => {
      const remaining = (socketsPerUser.get(user.id) ?? 1) - 1;
      if (remaining <= 0) {
        socketsPerUser.delete(user.id);
        void service.setConnected(user.id, false);
      } else {
        socketsPerUser.set(user.id, remaining);
      }
    });
  });

  return { io, service };
}
