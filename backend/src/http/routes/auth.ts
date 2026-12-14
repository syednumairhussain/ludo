import { Router } from 'express';
import { z } from 'zod';
import type { Db } from '../../db/db.js';
import { env } from '../../config/env.js';
import { verifyPassword } from '../../auth/password.js';
import { issueRefreshToken, revokeRefreshToken, rotateRefreshToken, signAccessToken } from '../../auth/tokens.js';
import { AppError } from '../errors.js';
import { asyncHandler, parseBody, parseQuery } from '../async.js';
import {
  createAccount,
  createGuest,
  emailTaken,
  findUserById,
  findUserByIdentifier,
  toPublicUser,
  touchLastSeen,
  usernameTaken,
  type UserRow,
} from '../../services/users.js';

const usernamePattern = /^[A-Za-z0-9_]{3,20}$/;

const registerSchema = z.object({
  email: z.string().email().max(160),
  password: z.string().min(8, 'Password must be at least 8 characters').max(72),
  username: z.string().regex(usernamePattern, 'Use 3-20 letters, numbers or underscores'),
  displayName: z.string().trim().min(2).max(30),
});

const loginSchema = z.object({
  identifier: z.string().trim().min(3).max(160),
  password: z.string().min(1, 'Password is required').max(72),
});

const guestSchema = z.object({
  displayName: z.string().trim().min(2).max(30).optional(),
});

const refreshSchema = z.object({ refreshToken: z.string().min(20) });

async function sessionFor(db: Db, user: UserRow, userAgent?: string) {
  const accessToken = signAccessToken({ sub: user.id, role: user.role, name: user.display_name });
  const refresh = await issueRefreshToken(db, user.id, userAgent);
  const full = await findUserById(db, user.id);
  return {
    user: full ? toPublicUser(full) : null,
    tokens: {
      accessToken,
      refreshToken: refresh.raw,
      accessExpiresIn: env.accessTokenTtl,
      refreshExpiresAt: refresh.expiresAt.toISOString(),
    },
  };
}

function assertActive(user: UserRow): void {
  if (user.is_banned) {
    throw new AppError(403, 'ACCOUNT_BANNED', user.ban_reason || 'This account has been suspended');
  }
}

export function authRoutes(db: Db): Router {
  const router = Router();

  router.post(
    '/register',
    asyncHandler(async (req, res) => {
      const input = parseBody(registerSchema, req);
      const id = await createAccount(db, {
        email: input.email,
        password: input.password,
        username: input.username,
        displayName: input.displayName,
      });
      const user = await findUserById(db, id);
      if (!user) throw new AppError(500, 'INTERNAL', 'Account creation failed');
      res.status(201).json(await sessionFor(db, user, req.headers['user-agent']));
    }),
  );

  router.post(
    '/login',
    asyncHandler(async (req, res) => {
      const input = parseBody(loginSchema, req);
      const user = await findUserByIdentifier(db, input.identifier);
      if (!user || !(await verifyPassword(input.password, user.password_hash))) {
        throw new AppError(401, 'INVALID_CREDENTIALS', 'Incorrect email/username or password');
      }
      assertActive(user);
      await touchLastSeen(db, user.id);
      const full = await findUserById(db, user.id);
      if (!full) throw new AppError(401, 'INVALID_CREDENTIALS', 'Account unavailable');
      res.json(await sessionFor(db, full, req.headers['user-agent']));
    }),
  );

  router.post(
    '/guest',
    asyncHandler(async (req, res) => {
      const input = parseBody(guestSchema, req);
      const id = await createGuest(db, input.displayName);
      const user = await findUserById(db, id);
      if (!user) throw new AppError(500, 'INTERNAL', 'Guest creation failed');
      res.status(201).json(await sessionFor(db, user, req.headers['user-agent']));
    }),
  );

  router.post(
    '/refresh',
    asyncHandler(async (req, res) => {
      const input = parseBody(refreshSchema, req);
      const rotated = await rotateRefreshToken(db, input.refreshToken, req.headers['user-agent']);
      if (!rotated) throw new AppError(401, 'INVALID_REFRESH', 'Session expired, please sign in again');
      const user = await findUserById(db, rotated.userId);
      if (!user) throw new AppError(401, 'INVALID_REFRESH', 'Account unavailable');
      assertActive(user);
      const accessToken = signAccessToken({ sub: user.id, role: user.role, name: user.display_name });
      res.json({
        user: toPublicUser(user),
        tokens: {
          accessToken,
          refreshToken: rotated.tokens.raw,
          accessExpiresIn: env.accessTokenTtl,
          refreshExpiresAt: rotated.tokens.expiresAt.toISOString(),
        },
      });
    }),
  );

  router.post(
    '/logout',
    asyncHandler(async (req, res) => {
      const parsed = refreshSchema.safeParse(req.body);
      if (parsed.success) await revokeRefreshToken(db, parsed.data.refreshToken);
      res.status(204).end();
    }),
  );

  router.get(
    '/username-available',
    asyncHandler(async (req, res) => {
      const query = parseQuery(z.object({ username: z.string().min(3).max(20) }), req);
      res.json({ available: !(await usernameTaken(db, query.username)) });
    }),
  );

  router.get(
    '/email-available',
    asyncHandler(async (req, res) => {
      const query = parseQuery(z.object({ email: z.string().email() }), req);
      res.json({ available: !(await emailTaken(db, query.email)) });
    }),
  );

  return router;
}
