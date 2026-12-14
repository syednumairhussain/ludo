import { Router } from 'express';
import { z } from 'zod';
import type { Db } from '../../db/db.js';
import { asyncHandler, parseBody } from '../async.js';
import { requireAuth } from '../../auth/middleware.js';
import { AppError } from '../errors.js';
import { newId } from '../../db/ids.js';

interface FriendRow {
  id: string;
  requester_id: string;
  addressee_id: string;
  status: 'pending' | 'accepted' | 'declined' | 'blocked';
  created_at: string;
  other_id: string;
  username: string;
  display_name: string;
  avatar: string;
  games_won: number;
}

function mapFriend(row: FriendRow, direction: 'incoming' | 'outgoing' | 'friend') {
  return {
    requestId: row.id,
    direction,
    status: row.status,
    since: row.created_at,
    user: {
      id: row.other_id,
      username: row.username,
      displayName: row.display_name,
      avatar: row.avatar,
      gamesWon: Number(row.games_won ?? 0),
    },
  };
}

export function socialRoutes(db: Db): Router {
  const router = Router();
  router.use(requireAuth);

  router.get(
    '/',
    asyncHandler(async (req, res) => {
      const me = req.user!.id;
      const rows = await db.query<FriendRow>(
        `select f.*, u.id as other_id, u.username, u.display_name, p.avatar, p.games_won
         from friends f
         join users u on u.id = case when f.requester_id = $1 then f.addressee_id else f.requester_id end
         join profiles p on p.user_id = u.id
         where f.requester_id = $1 or f.addressee_id = $1
         order by f.created_at desc`,
        [me],
      );
      const friends = rows.rows
        .filter((r) => r.status === 'accepted')
        .map((r) => mapFriend(r, 'friend'));
      const incoming = rows.rows
        .filter((r) => r.status === 'pending' && r.addressee_id === me)
        .map((r) => mapFriend(r, 'incoming'));
      const outgoing = rows.rows
        .filter((r) => r.status === 'pending' && r.requester_id === me)
        .map((r) => mapFriend(r, 'outgoing'));
      res.json({ friends, incoming, outgoing });
    }),
  );

  router.post(
    '/requests',
    asyncHandler(async (req, res) => {
      const { username } = parseBody(z.object({ username: z.string().trim().min(3).max(20) }), req);
      const me = req.user!.id;
      const target = await db.query<{ id: string; is_guest: boolean; is_banned: boolean }>(
        'select id, is_guest, is_banned from users where lower(username) = lower($1)',
        [username],
      );
      const user = target.rows[0];
      if (!user) throw new AppError(404, 'NOT_FOUND', 'No player with that username');
      if (user.id === me) throw new AppError(400, 'BAD_REQUEST', 'You cannot add yourself');
      if (user.is_banned) throw new AppError(400, 'BAD_REQUEST', 'That account is unavailable');
      if (user.is_guest) throw new AppError(400, 'BAD_REQUEST', 'Guest players cannot receive friend requests');

      const existing = await db.query<{ id: string; status: string; requester_id: string; addressee_id: string }>(
        `select id, status, requester_id, addressee_id from friends
         where (requester_id = $1 and addressee_id = $2) or (requester_id = $2 and addressee_id = $1)`,
        [me, user.id],
      );
      const row = existing.rows[0];
      if (row) {
        if (row.status === 'accepted') throw new AppError(409, 'CONFLICT', 'You are already friends');
        if (row.status === 'blocked') throw new AppError(403, 'FORBIDDEN', 'Friend request unavailable');
        if (row.status === 'pending' && row.requester_id === me) {
          throw new AppError(409, 'CONFLICT', 'Request already sent');
        }
        if (row.status === 'pending' && row.addressee_id === me) {
          const id = newId();
          await db.query('update friends set status = $1, updated_at = now() where id = $2', ['accepted', row.id]);
          await db.query(
            `insert into notifications (id, user_id, title, body, data)
             values ($1, $2, $3, $4, $5::jsonb)`,
            [id, user.id, 'Friend request accepted', `${req.user!.name} accepted your friend request`, JSON.stringify({ type: 'friend', requestId: row.id })],
          );
          res.json({ status: 'accepted' });
          return;
        }
        await db.query('update friends set status = $1, updated_at = now() where id = $2', ['pending', row.id]);
        res.status(201).json({ id: row.id, status: 'pending' });
        return;
      }

      const id = newId();
      await db.query('insert into friends (id, requester_id, addressee_id) values ($1, $2, $3)', [
        id,
        me,
        user.id,
      ]);
      const notificationId = newId();
      await db.query(
        `insert into notifications (id, user_id, title, body, data)
         values ($1, $2, $3, $4, $5::jsonb)`,
        [
          notificationId,
          user.id,
          'New friend request',
          `${req.user!.name} wants to be friends`,
          JSON.stringify({ type: 'friend_request', requestId: id }),
        ],
      );
      res.status(201).json({ id, status: 'pending' });
    }),
  );

  router.post(
    '/requests/:id/accept',
    asyncHandler(async (req, res) => {
      const row = await db.query<{ id: string; requester_id: string; status: string }>(
        'select id, requester_id, status from friends where id = $1 and addressee_id = $2',
        [req.params.id, req.user!.id],
      );
      const request = row.rows[0];
      if (!request) throw new AppError(404, 'NOT_FOUND', 'Friend request not found');
      if (request.status !== 'pending') throw new AppError(409, 'CONFLICT', 'This request is no longer pending');
      await db.query(`update friends set status = 'accepted', updated_at = now() where id = $1`, [request.id]);
      await db.query(
        `insert into notifications (id, user_id, title, body, data) values ($1, $2, $3, $4, $5::jsonb)`,
        [
          newId(),
          request.requester_id,
          'Friend request accepted',
          `${req.user!.name} accepted your friend request`,
          JSON.stringify({ type: 'friend', requestId: request.id }),
        ],
      );
      res.json({ status: 'accepted' });
    }),
  );

  router.post(
    '/requests/:id/decline',
    asyncHandler(async (req, res) => {
      const result = await db.query(
        `update friends set status = 'declined', updated_at = now()
         where id = $1 and addressee_id = $2 and status = 'pending'`,
        [req.params.id, req.user!.id],
      );
      if (result.rowCount === 0) throw new AppError(404, 'NOT_FOUND', 'Friend request not found');
      res.status(204).end();
    }),
  );

  router.delete(
    '/:id',
    asyncHandler(async (req, res) => {
      const result = await db.query(
        'delete from friends where id = $1 and (requester_id = $2 or addressee_id = $2)',
        [req.params.id, req.user!.id],
      );
      if (result.rowCount === 0) throw new AppError(404, 'NOT_FOUND', 'Friend not found');
      res.status(204).end();
    }),
  );

  return router;
}

export function notificationRoutes(db: Db): Router {
  const router = Router();
  router.use(requireAuth);

  router.get(
    '/',
    asyncHandler(async (req, res) => {
      const rows = await db.query(
        'select id, title, body, data, read_at, created_at from notifications where user_id = $1 order by created_at desc limit 50',
        [req.user!.id],
      );
      res.json({
        notifications: rows.rows.map((row) => ({
          id: row.id,
          title: row.title,
          body: row.body,
          data: row.data,
          read: Boolean(row.read_at),
          createdAt: row.created_at,
        })),
      });
    }),
  );

  router.post(
    '/:id/read',
    asyncHandler(async (req, res) => {
      await db.query('update notifications set read_at = now() where id = $1 and user_id = $2 and read_at is null', [
        req.params.id,
        req.user!.id,
      ]);
      res.status(204).end();
    }),
  );

  router.post(
    '/read-all',
    asyncHandler(async (req, res) => {
      await db.query('update notifications set read_at = now() where user_id = $1 and read_at is null', [
        req.user!.id,
      ]);
      res.status(204).end();
    }),
  );

  return router;
}
