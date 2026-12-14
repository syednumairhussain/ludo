import express, { type Express, type NextFunction, type Request, type Response } from 'express';
import helmet from 'helmet';
import cors from 'cors';
import rateLimit from 'express-rate-limit';
import { resolve } from 'node:path';
import type { Db } from '../db/db.js';
import { env } from '../config/env.js';
import { AppError } from './errors.js';
import { authRoutes } from './routes/auth.js';
import { meRoutes } from './routes/me.js';
import { publicRoutes } from './routes/public.js';
import { socialRoutes, notificationRoutes } from './routes/social.js';
import { roomRoutes } from './routes/rooms.js';
import { adminRoutes } from './routes/admin.js';
import type { GameService } from '../realtime/game-service.js';

export function buildApp(db: Db, service: GameService): Express {
  const app = express();
  app.disable('x-powered-by');
  if (env.trustProxy) app.set('trust proxy', 1);

  app.use(
    helmet({
      contentSecurityPolicy: {
        directives: {
          defaultSrc: ["'self'"],
          scriptSrc: ["'self'"],
          // Inline styles are limited to the admin dashboard's dynamic bar
          // heights; scripts remain restricted to same-origin files.
          styleSrc: ["'self'", "'unsafe-inline'"],
          imgSrc: ["'self'", 'data:'],
          connectSrc: ["'self'", 'ws:', 'wss:'],
          fontSrc: ["'self'"],
          objectSrc: ["'none'"],
          frameAncestors: ["'none'"],
        },
      },
      crossOriginResourcePolicy: { policy: 'same-site' },
    }),
  );
  app.use(
    cors({
      origin: env.corsOrigins.includes('*') ? true : env.corsOrigins,
      credentials: false,
    }),
  );
  app.use(express.json({ limit: '128kb' }));

  app.use(
    '/api',
    rateLimit({
      windowMs: 60_000,
      limit: 300,
      standardHeaders: 'draft-7',
      legacyHeaders: false,
      message: { error: { code: 'RATE_LIMITED', message: 'Too many requests, please slow down' } },
    }),
  );

  const authLimiter = rateLimit({
    windowMs: 15 * 60_000,
    limit: 40,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    message: { error: { code: 'RATE_LIMITED', message: 'Too many attempts, try again later' } },
  });

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok', uptime: Math.round(process.uptime()), time: new Date().toISOString() });
  });

  app.use('/api/auth', authLimiter, authRoutes(db));
  app.use('/api/me', meRoutes(db));
  app.use('/api/me/notifications', notificationRoutes(db));
  app.use('/api/friends', socialRoutes(db));
  app.use('/api', publicRoutes(db));
  app.use('/api/rooms', roomRoutes(service));
  app.use('/api/admin', adminRoutes(db));

  const adminDir = resolve(process.cwd(), 'public/admin');
  app.use('/admin', express.static(adminDir, { index: 'index.html', maxAge: '1h' }));
  app.get('/admin', (_req, res) => res.redirect('/admin/'));

  app.use((req, res, next) => {
    if (req.path.startsWith('/api')) {
      next(new AppError(404, 'NOT_FOUND', 'Endpoint not found'));
      return;
    }
    res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Not found' } });
  });

  app.use((error: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (error instanceof AppError) {
      res.status(error.status).json({ error: { code: error.code, message: error.message, details: error.details } });
      return;
    }
    if (error instanceof SyntaxError && 'body' in error) {
      res.status(400).json({ error: { code: 'BAD_JSON', message: 'Malformed JSON body' } });
      return;
    }
    console.error('Unhandled request error', error);
    res.status(500).json({ error: { code: 'INTERNAL', message: 'Internal server error' } });
  });

  return app;
}
