import { Router } from 'express';
import { z } from 'zod';
import type { Db } from '../../db/db.js';
import { asyncHandler, parseBody, parseQuery } from '../async.js';
import { requireAuth } from '../../auth/middleware.js';
import { AppError } from '../errors.js';
import { findUserById, toPublicUser } from '../../services/users.js';

const avatarIds = ['avatar_1', 'avatar_2', 'avatar_3', 'avatar_4', 'avatar_5', 'avatar_6', 'avatar_7', 'avatar_8'];

const updateProfileSchema = z.object({
  displayName: z.string().trim().min(2).max(30).optional(),
  bio: z.string().trim().max(160).optional(),
  avatar: z.enum(avatarIds as [string, ...string[]]).optional(),
  country: z.string().trim().max(56).nullable().optional(),
});

const settingsSchema = z.object({
  soundEnabled: z.boolean().optional(),
  musicEnabled: z.boolean().optional(),
  hapticsEnabled: z.boolean().optional(),
  theme: z.enum(['light', 'dark', 'system']).optional(),
  language: z.string().min(2).max(8).optional(),
  notificationsEnabled: z.boolean().optional(),
});

const historyQuery = z.object({
  page: z.coerce.number().int().min(1).max(1000).default(1),
  limit: z.coerce.number().int().min(1).max(50).default(20),
});

export function meRoutes(db: Db): Router {
  const router = Router();
  router.use(requireAuth);

  router.get(
    '/',
    asyncHandler(async (req, res) => {
      const user = await findUserById(db, req.user!.id);
      if (!user) throw new AppError(404, 'NOT_FOUND', 'Account not found');
      const settings = await db.query('select * from user_settings where user_id = $1', [user.id]);
      res.json({ user: toPublicUser(user), settings: mapSettings(settings.rows[0]) });
    }),
  );

  router.patch(
    '/',
    asyncHandler(async (req, res) => {
      const input = parseBody(updateProfileSchema, req);
      await db.transaction(async (tx) => {
        if (input.displayName !== undefined) {
          await tx.query('update users set display_name = $1 where id = $2', [input.displayName, req.user!.id]);
        }
        const fields: string[] = [];
        const values: unknown[] = [];
        if (input.bio !== undefined) {
          fields.push(`bio = $${fields.length + 1}`);
          values.push(input.bio);
        }
        if (input.avatar !== undefined) {
          fields.push(`avatar = $${fields.length + 1}`);
          values.push(input.avatar);
        }
        if (input.country !== undefined) {
          fields.push(`country = $${fields.length + 1}`);
          values.push(input.country);
        }
        if (fields.length > 0) {
          values.push(req.user!.id);
          await tx.query(
            `update profiles set ${fields.join(', ')}, updated_at = now() where user_id = $${values.length}`,
            values,
          );
        }
      });
      const user = await findUserById(db, req.user!.id);
      res.json({ user: user ? toPublicUser(user) : null });
    }),
  );

  router.get(
    '/settings',
    asyncHandler(async (req, res) => {
      const result = await db.query('select * from user_settings where user_id = $1', [req.user!.id]);
      res.json({ settings: mapSettings(result.rows[0]) });
    }),
  );

  router.put(
    '/settings',
    asyncHandler(async (req, res) => {
      const input = parseBody(settingsSchema, req);
      const map: Record<string, string> = {
        soundEnabled: 'sound_enabled',
        musicEnabled: 'music_enabled',
        hapticsEnabled: 'haptics_enabled',
        theme: 'theme',
        language: 'language',
        notificationsEnabled: 'notifications_enabled',
      };
      const fields: string[] = [];
      const values: unknown[] = [];
      for (const [key, column] of Object.entries(map)) {
        const value = (input as Record<string, unknown>)[key];
        if (value !== undefined) {
          fields.push(`${column} = $${fields.length + 1}`);
          values.push(value);
        }
      }
      if (fields.length > 0) {
        values.push(req.user!.id);
        await db.query(
          `update user_settings set ${fields.join(', ')}, updated_at = now() where user_id = $${values.length}`,
          values,
        );
      }
      const result = await db.query('select * from user_settings where user_id = $1', [req.user!.id]);
      res.json({ settings: mapSettings(result.rows[0]) });
    }),
  );

  router.get(
    '/history',
    asyncHandler(async (req, res) => {
      const query = parseQuery(historyQuery, req);
      const offset = (query.page - 1) * query.limit;
      const rows = await db.query<{
        id: string;
        mode: number;
        status: string;
        created_at: string;
        finished_at: string | null;
        result_rank: number | null;
        tokens_home: number;
        player_count: number;
        winner_id: string | null;
        rankings: string[] | null;
        winner_name: string | null;
      }>(
        `select g.id, g.mode, g.status, g.created_at, g.finished_at, gp.result_rank, gp.tokens_home,
                (select count(*)::int from game_players x where x.game_id = g.id) as player_count,
                gr.winner_id, gr.rankings,
                (select u.display_name from users u where u.id = gr.winner_id) as winner_name
         from game_players gp
         join games g on g.id = gp.game_id
         left join game_results gr on gr.game_id = g.id
         where gp.user_id = $1
         order by g.created_at desc
         limit $2 offset $3`,
        [req.user!.id, query.limit, offset],
      );
      const count = await db.query<{ count: number }>(
        'select count(*)::int as count from game_players where user_id = $1',
        [req.user!.id],
      );
      res.json({
        page: query.page,
        limit: query.limit,
        total: Number(count.rows[0]?.count ?? 0),
        games: rows.rows.map((row) => ({
          id: row.id,
          mode: row.mode,
          status: row.status,
          createdAt: row.created_at,
          finishedAt: row.finished_at,
          rank: row.result_rank,
          tokensHome: row.tokens_home,
          playerCount: Number(row.player_count),
          winnerId: row.winner_id,
          winnerName: row.winner_name,
          rankings: row.rankings ?? [],
        })),
      });
    }),
  );

  return router;
}

function mapSettings(row: Record<string, unknown> | undefined) {
  if (!row) {
    return {
      soundEnabled: true,
      musicEnabled: false,
      hapticsEnabled: true,
      theme: 'system',
      language: 'en',
      notificationsEnabled: true,
    };
  }
  return {
    soundEnabled: Boolean(row.sound_enabled),
    musicEnabled: Boolean(row.music_enabled),
    hapticsEnabled: Boolean(row.haptics_enabled),
    theme: String(row.theme ?? 'system'),
    language: String(row.language ?? 'en'),
    notificationsEnabled: Boolean(row.notifications_enabled),
  };
}
