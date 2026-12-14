import { Router } from 'express';
import { z } from 'zod';
import type { Db } from '../../db/db.js';
import { asyncHandler, parseQuery } from '../async.js';
import { optionalAuth, requireAuth } from '../../auth/middleware.js';
import { AppError } from '../errors.js';
import { findUserById, listLeaderboard, toPublicUser } from '../../services/users.js';

const leaderboardQuery = z.object({
  period: z.enum(['all', 'weekly']).default('all'),
  limit: z.coerce.number().int().min(1).max(100).default(50),
  page: z.coerce.number().int().min(1).max(1000).default(1),
});

export function publicRoutes(db: Db): Router {
  const router = Router();

  router.get(
    '/leaderboard',
    asyncHandler(async (req, res) => {
      const query = parseQuery(leaderboardQuery, req);
      if (query.period === 'all') {
        const offset = (query.page - 1) * query.limit;
        res.json({ period: 'all', entries: await listLeaderboard(db, query.limit, offset) });
        return;
      }

      const offset = (query.page - 1) * query.limit;
      const rows = await db.query<{
        id: string;
        username: string;
        display_name: string;
        avatar: string;
        games_played: number;
        wins: number;
      }>(
        `select u.id, u.username, u.display_name, p.avatar,
                count(*)::int as games_played,
                count(*) filter (where gr.winner_id = u.id)::int as wins
         from game_players gp
         join games g on g.id = gp.game_id and g.status = 'finished'
         join game_results gr on gr.game_id = g.id
         join users u on u.id = gp.user_id
         join profiles p on p.user_id = u.id
         where g.finished_at > now() - interval '7 days' and u.is_banned = false
         group by u.id, u.username, u.display_name, p.avatar
         order by wins desc, games_played desc, u.created_at asc
         limit $1 offset $2`,
        [query.limit, offset],
      );
      res.json({
        period: 'weekly',
        entries: rows.rows.map((row, index) => ({
          rank: offset + index + 1,
          id: row.id,
          username: row.username,
          displayName: row.display_name,
          avatar: row.avatar,
          stats: {
            gamesPlayed: Number(row.games_played),
            gamesWon: Number(row.wins),
            winRate: Number(row.games_played) ? Math.round((Number(row.wins) / Number(row.games_played)) * 1000) / 10 : 0,
          },
        })),
      });
    }),
  );

  router.get(
    '/users/:id',
    asyncHandler(async (req, res) => {
      const user = await findUserById(db, req.params.id);
      if (!user || user.is_guest) throw new AppError(404, 'NOT_FOUND', 'Player not found');
      const friends = await db.query<{ count: number }>(
        `select count(*)::int as count from friends
         where status = 'accepted' and (requester_id = $1 or addressee_id = $1)`,
        [user.id],
      );
      res.json({ user: { ...toPublicUser(user), friendCount: Number(friends.rows[0]?.count ?? 0) } });
    }),
  );

  router.get(
    '/games/:id',
    optionalAuth,
    asyncHandler(async (req, res) => {
      const game = await db.query<{
        id: string;
        mode: number;
        status: string;
        state: unknown;
        created_at: string;
        finished_at: string | null;
      }>('select id, mode, status, state, created_at, finished_at from games where id = $1', [req.params.id]);
      const row = game.rows[0];
      if (!row) throw new AppError(404, 'NOT_FOUND', 'Game not found');

      const players = await db.query<{
        seat: number;
        user_id: string | null;
        name: string;
        is_ai: boolean;
        difficulty: string | null;
        color: string;
        result_rank: number | null;
        tokens_home: number;
        captures: number;
        avatar: string | null;
      }>(
        `select gp.seat, gp.user_id, gp.name, gp.is_ai, gp.difficulty, gp.color,
                gp.result_rank, gp.tokens_home, gp.captures, p.avatar
         from game_players gp left join profiles p on p.user_id = gp.user_id
         where gp.game_id = $1 order by gp.seat asc`,
        [row.id],
      );

      const isParticipant = Boolean(req.user && players.rows.some((p) => p.user_id === req.user!.id));
      const state = row.state as { players?: Array<{ id: string }> } | null;
      const result = await db.query<{ winner_id: string | null; rankings: string[] }>(
        'select winner_id, rankings from game_results where game_id = $1',
        [row.id],
      );

      res.json({
        id: row.id,
        mode: row.mode,
        status: row.status,
        createdAt: row.created_at,
        finishedAt: row.finished_at,
        winnerId: result.rows[0]?.winner_id ?? null,
        rankings: result.rows[0]?.rankings ?? [],
        players: players.rows.map((p) => ({
          seat: p.seat,
          userId: p.user_id,
          name: p.name,
          isAI: p.is_ai,
          difficulty: p.difficulty,
          color: p.color,
          rank: p.result_rank,
          tokensHome: p.tokens_home,
          captures: p.captures,
          avatar: p.avatar,
        })),
        // Full live state is only visible to participants; everyone else gets
        // the finished summary.
        state: isParticipant || row.status === 'finished' ? state : null,
      });
    }),
  );

  router.post(
    '/reports',
    requireAuth,
    asyncHandler(async (req, res) => {
      const body = z
        .object({
          reportedUserId: z.string().min(1),
          reason: z.enum(['abuse', 'cheating', 'inappropriate_name', 'harassment', 'other']),
          details: z.string().trim().max(500).default(''),
        })
        .parse(req.body);
      if (body.reportedUserId === req.user!.id) {
        throw new AppError(400, 'BAD_REQUEST', 'You cannot report yourself');
      }
      const target = await findUserById(db, body.reportedUserId);
      if (!target) throw new AppError(404, 'NOT_FOUND', 'Player not found');
      const open = await db.query(
        `select 1 from reports where reporter_id = $1 and reported_id = $2 and status in ('open', 'reviewing')`,
        [req.user!.id, body.reportedUserId],
      );
      if (open.rows.length > 0) throw new AppError(409, 'CONFLICT', 'You already reported this player');
      const { newId } = await import('../../db/ids.js');
      const id = newId();
      await db.query(
        'insert into reports (id, reporter_id, reported_id, reason, details) values ($1, $2, $3, $4, $5)',
        [id, req.user!.id, body.reportedUserId, body.reason, body.details],
      );
      res.status(201).json({ id, status: 'open' });
    }),
  );

  return router;
}
