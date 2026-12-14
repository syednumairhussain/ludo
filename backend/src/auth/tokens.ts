import { createHash } from 'node:crypto';
import jwt, { type SignOptions } from 'jsonwebtoken';
import { env } from '../config/env.js';
import { newId, newOpaqueToken } from '../db/ids.js';
import type { Db } from '../db/db.js';

export interface AccessClaims {
  sub: string;
  role: 'player' | 'admin';
  name: string;
}

export interface IssuedTokens {
  accessToken: string;
  refreshToken: string;
  accessExpiresIn: string;
  refreshExpiresAt: string;
}

export function signAccessToken(claims: AccessClaims): string {
  return jwt.sign(claims, env.jwtSecret, {
    expiresIn: env.accessTokenTtl as SignOptions['expiresIn'],
    issuer: 'ludo-api',
    audience: 'ludo-app',
  });
}

export function verifyAccessToken(token: string): AccessClaims {
  const decoded = jwt.verify(token, env.jwtSecret, {
    issuer: 'ludo-api',
    audience: 'ludo-app',
  });
  if (typeof decoded === 'string' || !decoded.sub) throw new Error('Malformed token');
  return {
    sub: String(decoded.sub),
    role: decoded.role === 'admin' ? 'admin' : 'player',
    name: String(decoded.name ?? ''),
  };
}

function hashRefresh(raw: string): string {
  return createHash('sha256').update(raw).digest('hex');
}

export async function issueRefreshToken(
  db: Db,
  userId: string,
  userAgent?: string,
): Promise<{ raw: string; expiresAt: Date }> {
  const raw = newOpaqueToken(48);
  const expiresAt = new Date(Date.now() + env.refreshTokenDays * 24 * 60 * 60 * 1000);
  await db.query(
    `insert into refresh_tokens (id, user_id, token_hash, expires_at, user_agent)
     values ($1, $2, $3, $4, $5)`,
    [newId(), userId, hashRefresh(raw), expiresAt.toISOString(), userAgent ?? null],
  );
  return { raw, expiresAt };
}

export async function rotateRefreshToken(
  db: Db,
  raw: string,
  userAgent?: string,
): Promise<{ userId: string; tokens: { raw: string; expiresAt: Date } } | null> {
  const hash = hashRefresh(raw);
  const result = await db.query<{
    id: string;
    user_id: string;
    expires_at: string;
    revoked_at: string | null;
  }>('select id, user_id, expires_at, revoked_at from refresh_tokens where token_hash = $1', [hash]);
  const row = result.rows[0];
  if (!row || row.revoked_at) return null;
  if (new Date(row.expires_at).getTime() < Date.now()) return null;

  await db.query('update refresh_tokens set revoked_at = now() where id = $1', [row.id]);
  const tokens = await issueRefreshToken(db, row.user_id, userAgent);
  return { userId: row.user_id, tokens };
}

export async function revokeRefreshToken(db: Db, raw: string): Promise<void> {
  await db.query('update refresh_tokens set revoked_at = now() where token_hash = $1 and revoked_at is null', [
    hashRefresh(raw),
  ]);
}

export async function revokeAllForUser(db: Db, userId: string): Promise<void> {
  await db.query('update refresh_tokens set revoked_at = now() where user_id = $1 and revoked_at is null', [userId]);
}

export function accessExpiryLabel(): string {
  return env.accessTokenTtl;
}
