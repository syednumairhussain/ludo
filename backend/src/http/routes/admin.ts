import { Router } from 'express';
import { z } from 'zod';
import type { Db } from '../../db/db.js';
import { asyncHandler, parseBody, parseQuery } from '../async.js';
import { requireAdmin, requireAuth } from '../../auth/middleware.js';
import { AppError } from '../errors.js';
import { revokeAllForUser } from '../../auth/tokens.js';

const userQuery = z.object({
  search: z.string().trim().max(80).default(''),
  page: z.coerce.number().int().min(1).max(10000).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(25),
});

const gamesQuery = z.object({
  status: z.enum(['active', 'finished', 'abandoned', '']).default(''),
  mode: z.enum(['4', '6', '']).default(''),
  page: z.coerce.number().int().min(1).max(10000).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(25),
});

const updateUserSchema = z.object({
  isBanned: z.boolean().optional(),
  banReason: z.string().trim().max(200).optional(),
  role: z.enum(['player', 'admin']).optional(),
});

export function adminRoutes(db: Db): Router {
  const router = Router();
  router.use(requireAuth, requireAdmin);

  router.get(
    '/overview',
    asyncHandler(async (_req, res) => {
      const totals = await db.query<Record<string, number>>(
        `select
           (select count(*)::int from users) as users,
           (select count(*)::int from users where is_guest = false) as registered_users,
           (select count(*)::int from users where is_guest = true) as guests,
           (select count(*)::int from games) as total_games,
           (select count(*)::int from games where status = 'active') as active_games,
           (select count(*)::int from games where status = 'finished') as finished_games,
           (select count(*)::int from reports where status in ('open', 'reviewing')) as open_reports,
           (select count(*)::int from users where created_at > now() - interval '7 days') as new_users_7d,
           (select count(distinct g.id)::int from games g join game_players gp on gp.game_id = g.id
             where gp.is_ai = true and g.created_at > now() - interval '7 days') as ai_games_7d`,
      );
      const daily = await db.query<{ day: string; games: number }>(
        `select to_char(created_at, 'YYYY-MM-DD') as day, count(*)::int as games
         from games where created_at > now() - interval '7 days'
         group by 1 order by 1 asc`,
      );
      const recent = await db.query<Record<string, unknown>>(
        `select g.id, g.mode, g.status, g.created_at, g.finished_at,
                (select count(*)::int from game_players p where p.game_id = g.id) as player_count,
                gr.winner_id,
                (select u.display_name from users u where u.id = gr.winner_id) as winner_name
         from games g left join game_results gr on gr.game_id = g.id
         order by g.created_at desc limit 8`,
      );
      const top = await db.query(
        `select u.id, u.username, u.display_name, p.games_won, p.games_played, p.best_streak
         from profiles p join users u on u.id = p.user_id
         where u.is_guest = false and p.games_played > 0
         order by p.games_won desc, p.games_played desc limit 5`,
      );
      res.json({
        totals: Object.fromEntries(Object.entries(totals.rows[0] ?? {}).map(([k, v]) => [k, Number(v)])),
        daily: daily.rows.map((r) => ({ day: r.day, games: Number(r.games) })),
        recentGames: recent.rows.map(mapGameRow),
        topPlayers: top.rows.map((r) => ({
          id: r.id,
          username: r.username,
          displayName: r.display_name,
          gamesWon: Number(r.games_won),
          gamesPlayed: Number(r.games_played),
          bestStreak: Number(r.best_streak),
        })),
      });
    }),
  );

  router.get(
    '/users',
    asyncHandler(async (req, res) => {
      const query = parseQuery(userQuery, req);
      const pattern = `%${query.search.toLowerCase()}%`;
      const offset = (query.page - 1) * query.limit;
      const rows = await db.query(
        `select u.id, u.email, u.username, u.display_name, u.role, u.is_guest, u.is_banned,
                u.ban_reason, u.created_at, u.last_seen_at,
                p.avatar, p.games_played, p.games_won, p.tokens_captured, p.best_streak
         from users u join profiles p on p.user_id = u.id
         where $1 = '' or lower(u.username) like $2 or lower(u.display_name) like $2
            or lower(coalesce(u.email, '')) like $2
         order by u.created_at desc limit $3 offset $4`,
        [query.search, pattern, query.limit, offset],
      );
      const count = await db.query<{ count: number }>(
        `select count(*)::int as count from users u
         where $1 = '' or lower(u.username) like $2 or lower(u.display_name) like $2
            or lower(coalesce(u.email, '')) like $2`,
        [query.search, pattern],
      );
      res.json({
        page: query.page,
        limit: query.limit,
        total: Number(count.rows[0]?.count ?? 0),
        users: rows.rows.map((r) => ({
          id: r.id,
          email: r.email,
          username: r.username,
          displayName: r.display_name,
          role: r.role,
          isGuest: r.is_guest,
          isBanned: r.is_banned,
          banReason: r.ban_reason,
          createdAt: r.created_at,
          lastSeenAt: r.last_seen_at,
          avatar: r.avatar,
          gamesPlayed: Number(r.games_played),
          gamesWon: Number(r.games_won),
          tokensCaptured: Number(r.tokens_captured),
          bestStreak: Number(r.best_streak),
        })),
      });
    }),
  );

  router.patch(
    '/users/:id',
    asyncHandler(async (req, res) => {
      const input = parseBody(updateUserSchema, req);
      const target = await db.query<{ id: string; role: string }>('select id, role from users where id = $1', [
        req.params.id,
      ]);
      if (!target.rows[0]) throw new AppError(404, 'NOT_FOUND', 'User not found');
      if (req.params.id === req.user!.id && (input.isBanned || input.role === 'player')) {
        throw new AppError(400, 'BAD_REQUEST', 'You cannot ban or demote your own account');
      }
      const fields: string[] = [];
      const values: unknown[] = [];
      if (input.isBanned !== undefined) {
        fields.push(`is_banned = $${fields.length + 1}`);
        values.push(input.isBanned);
        if (!input.isBanned) {
          fields.push('ban_reason = null');
        }
      }
      if (input.banReason !== undefined) {
        fields.push(`ban_reason = $${fields.length + 1}`);
        values.push(input.banReason || null);
      }
      if (input.role !== undefined) {
        fields.push(`role = $${fields.length + 1}`);
        values.push(input.role);
      }
      if (fields.length > 0) {
        values.push(req.params.id);
        await db.query(`update users set ${fields.join(', ')} where id = $${values.length}`, values);
      }
      if (input.isBanned) await revokeAllForUser(db, req.params.id);
      const updated = await db.query(
        'select id, username, display_name, role, is_banned, ban_reason from users where id = $1',
        [req.params.id],
      );
      res.json({ user: updated.rows[0] });
    }),
  );

  router.get(
    '/games',
    asyncHandler(async (req, res) => {
      const query = parseQuery(gamesQuery, req);
      const offset = (query.page - 1) * query.limit;
      const rows = await db.query(
        `select g.id, g.mode, g.status, g.created_at, g.finished_at, g.room_id,
                (select count(*)::int from game_players p where p.game_id = g.id) as player_count,
                (select count(*)::int from game_players p where p.game_id = g.id and p.is_ai = true) as ai_count,
                gr.winner_id,
                (select u.display_name from users u where u.id = gr.winner_id) as winner_name
         from games g left join game_results gr on gr.game_id = g.id
         where ($1 = '' or g.status = $1) and ($2 = '' or g.mode = $2::int)
         order by g.created_at desc limit $3 offset $4`,
        [query.status, query.mode, query.limit, offset],
      );
      const count = await db.query<{ count: number }>(
        `select count(*)::int as count from games g
         where ($1 = '' or g.status = $1) and ($2 = '' or g.mode = $2::int)`,
        [query.status, query.mode],
      );
      res.json({
        page: query.page,
        limit: query.limit,
        total: Number(count.rows[0]?.count ?? 0),
        games: rows.rows.map((r) => ({ ...mapGameRow(r), roomId: r.room_id })),
      });
    }),
  );

  router.get(
    '/games/:id',
    asyncHandler(async (req, res) => {
      const game = await db.query<Record<string, unknown>>(
        `select g.*, gr.winner_id, gr.rankings, gr.duration_seconds
         from games g left join game_results gr on gr.game_id = g.id where g.id = $1`,
        [req.params.id],
      );
      if (!game.rows[0]) throw new AppError(404, 'NOT_FOUND', 'Game not found');
      const players = await db.query(
        `select gp.*, u.username from game_players gp left join users u on u.id = gp.user_id
         where gp.game_id = $1 order by gp.seat asc`,
        [req.params.id],
      );
      const moves = await db.query(
        `select seq, seat, user_id, type, payload, created_at from moves
         where game_id = $1 order by seq asc limit 500`,
        [req.params.id],
      );
      res.json({
        game: {
          id: game.rows[0].id,
          mode: game.rows[0].mode,
          status: game.rows[0].status,
          createdAt: game.rows[0].created_at,
          finishedAt: game.rows[0].finished_at,
          winnerId: game.rows[0].winner_id,
          rankings: game.rows[0].rankings ?? [],
          durationSeconds: game.rows[0].duration_seconds,
          state: game.rows[0].state,
        },
        players: players.rows,
        moves: moves.rows,
      });
    }),
  );

  router.get(
    '/reports',
    asyncHandler(async (req, res) => {
      const status = typeof req.query.status === 'string' ? req.query.status : '';
      const rows = await db.query(
        `select r.*, rp.username as reporter_username, rp.display_name as reporter_name,
                tg.username as reported_username, tg.display_name as reported_name
         from reports r
         join users rp on rp.id = r.reporter_id
         join users tg on tg.id = r.reported_id
         where ($1 = '' or r.status = $1)
         order by r.created_at desc limit 200`,
        [status],
      );
      res.json({
        reports: rows.rows.map((r) => ({
          id: r.id,
          reason: r.reason,
          details: r.details,
          status: r.status,
          createdAt: r.created_at,
          resolvedAt: r.resolved_at,
          reporter: { id: r.reporter_id, username: r.reporter_username, displayName: r.reporter_name },
          reported: { id: r.reported_id, username: r.reported_username, displayName: r.reported_name },
        })),
      });
    }),
  );

  router.patch(
    '/reports/:id',
    asyncHandler(async (req, res) => {
      const input = parseBody(
        z.object({ status: z.enum(['open', 'reviewing', 'resolved', 'dismissed']) }),
        req,
      );
      const result = await db.query(
        `update reports set status = $1, resolved_at = case when $1 in ('resolved', 'dismissed') then now() else null end,
           resolved_by = $2 where id = $3`,
        [input.status, req.user!.id, req.params.id],
      );
      if (result.rowCount === 0) throw new AppError(404, 'NOT_FOUND', 'Report not found');
      res.json({ status: input.status });
    }),
  );

  router.get(
    '/settings',
    asyncHandler(async (_req, res) => {
      const rows = await db.query('select key, value, updated_at from app_settings order by key');
      res.json({
        settings: rows.rows.map((r) => ({ key: r.key, value: r.value, updatedAt: r.updated_at })),
      });
    }),
  );

  router.put(
    '/settings/:key',
    asyncHandler(async (req, res) => {
      const body = parseBody(z.object({ value: z.unknown() }), req);
      const key = req.params.key;
      if (!/^[a-z0-9_.-]{2,60}$/i.test(key)) throw new AppError(400, 'BAD_REQUEST', 'Invalid setting key');
      await db.query(
        `insert into app_settings (key, value, updated_at, updated_by)
         values ($1, $2::jsonb, now(), $3)
         on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by`,
        [key, JSON.stringify(body.value), req.user!.id],
      );
      res.json({ key, value: body.value });
    }),
  );

  return router;
}

function mapGameRow(r: Record<string, unknown>) {
  return {
    id: r.id,
    mode: Number(r.mode),
    status: r.status,
    createdAt: r.created_at,
    finishedAt: r.finished_at,
    playerCount: Number(r.player_count ?? 0),
    aiCount: Number(r.ai_count ?? 0),
    winnerId: r.winner_id ?? null,
    winnerName: r.winner_name ?? null,
  };
}
