import type { NextFunction, Request, Response } from 'express';
import { verifyAccessToken } from './tokens.js';
import { AppError } from '../http/errors.js';

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      user?: { id: string; role: 'player' | 'admin'; name: string };
    }
  }
}

function readBearer(req: Request): string | null {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) return null;
  const token = header.slice('Bearer '.length).trim();
  return token.length > 0 ? token : null;
}

export function requireAuth(req: Request, _res: Response, next: NextFunction): void {
  const token = readBearer(req);
  if (!token) return next(new AppError(401, 'UNAUTHORIZED', 'Authentication required'));
  try {
    const claims = verifyAccessToken(token);
    req.user = { id: claims.sub, role: claims.role, name: claims.name };
    next();
  } catch {
    next(new AppError(401, 'TOKEN_EXPIRED', 'Session expired, please sign in again'));
  }
}

export function optionalAuth(req: Request, _res: Response, next: NextFunction): void {
  const token = readBearer(req);
  if (token) {
    try {
      const claims = verifyAccessToken(token);
      req.user = { id: claims.sub, role: claims.role, name: claims.name };
    } catch {
      // Anonymous access is allowed on public endpoints.
    }
  }
  next();
}

export function requireAdmin(req: Request, _res: Response, next: NextFunction): void {
  if (req.user?.role !== 'admin') {
    return next(new AppError(403, 'FORBIDDEN', 'Administrator access required'));
  }
  next();
}
