import 'dotenv/config';

function int(name: string, fallback: number): number {
  const raw = process.env[name];
  if (!raw) return fallback;
  const value = Number.parseInt(raw, 10);
  return Number.isFinite(value) ? value : fallback;
}

function bool(name: string, fallback: boolean): boolean {
  const raw = process.env[name];
  if (raw === undefined) return fallback;
  return ['1', 'true', 'yes', 'on'].includes(raw.toLowerCase());
}

const nodeEnv = process.env.NODE_ENV ?? 'development';
const isProduction = nodeEnv === 'production';
const jwtSecret = process.env.JWT_SECRET ?? '';

if (isProduction && jwtSecret.length < 32) {
  throw new Error('JWT_SECRET must be at least 32 characters in production');
}

export const env = {
  nodeEnv,
  isProduction,
  port: int('PORT', 4000),
  databaseUrl: process.env.DATABASE_URL ?? '',
  jwtSecret: jwtSecret || 'development-only-secret-change-me-please-32chars',
  accessTokenTtl: process.env.ACCESS_TOKEN_TTL ?? '30m',
  refreshTokenDays: int('REFRESH_TOKEN_DAYS', 30),
  corsOrigins: (process.env.CORS_ORIGIN ?? '*')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean),
  adminEmail: (process.env.ADMIN_EMAIL ?? '').toLowerCase(),
  adminPassword: process.env.ADMIN_PASSWORD ?? '',
  aiTurnDelayMs: int('AI_TURN_DELAY_MS', 900),
  matchmakingAiFillSeconds: int('MATCHMAKING_AI_FILL_SECONDS', 10),
  maxRoomsPerUser: int('MAX_ROOMS_PER_USER', 3),
  roomIdleMinutes: int('ROOM_IDLE_MINUTES', 45),
  reconnectGraceSeconds: int('RECONNECT_GRACE_SECONDS', 120),
  trustProxy: bool('TRUST_PROXY', false),
  fcm: {
    projectId: process.env.FCM_PROJECT_ID ?? '',
    clientEmail: process.env.FCM_CLIENT_EMAIL ?? '',
    privateKey: (process.env.FCM_PRIVATE_KEY ?? '').replace(/\\n/g, '\n'),
  },
} as const;

export type AppEnv = typeof env;
