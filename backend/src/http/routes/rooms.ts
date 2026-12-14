import { Router } from 'express';
import { z } from 'zod';
import { asyncHandler, parseBody } from '../async.js';
import { requireAuth } from '../../auth/middleware.js';
import { GameService } from '../../realtime/game-service.js';
import type { Difficulty, GameMode } from '../../engine/types.js';

const createSchema = z.object({
  mode: z.union([z.literal(4), z.literal(6)]),
  visibility: z.enum(['private', 'public']).default('private'),
  fillWithBots: z.boolean().default(false),
  aiDifficulty: z.enum(['easy', 'medium', 'hard']).default('medium'),
});

const inviteSchema = z.object({ username: z.string().trim().min(3).max(20) });

export function roomRoutes(service: GameService): Router {
  const router = Router();
  router.use(requireAuth);

  router.post(
    '/',
    asyncHandler(async (req, res) => {
      const input = parseBody(createSchema, req);
      let room = await service.createRoom(req.user!.id, {
        mode: input.mode as GameMode,
        visibility: input.visibility,
        aiDifficulty: input.aiDifficulty as Difficulty,
      });
      if (input.fillWithBots) {
        for (let i = 0; i < input.mode - 1; i++) {
          room = await service.addBot(req.user!.id, input.aiDifficulty as Difficulty);
        }
      }
      res.status(201).json({ room });
    }),
  );

  router.post(
    '/join',
    asyncHandler(async (req, res) => {
      const input = parseBody(z.object({ code: z.string().trim().length(6) }), req);
      res.json({ room: await service.joinRoom(req.user!.id, input.code) });
    }),
  );

  router.get(
    '/',
    asyncHandler(async (req, res) => {
      const mode = req.query.mode === '6' ? 6 : req.query.mode === '4' ? 4 : undefined;
      res.json({ rooms: await service.listPublicRooms(mode) });
    }),
  );

  router.get(
    '/:code',
    asyncHandler(async (req, res) => {
      const room = await service.publicRoomByCode(req.params.code);
      if (!room) {
        res.status(404).json({ error: { code: 'ROOM_NOT_FOUND', message: 'No room with that code' } });
        return;
      }
      res.json({ room });
    }),
  );

  router.post(
    '/:code/invite',
    asyncHandler(async (req, res) => {
      const input = parseBody(inviteSchema, req);
      await service.invite(req.user!.id, req.params.code, input.username);
      res.status(202).json({ invited: true });
    }),
  );

  return router;
}
