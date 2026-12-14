import { env } from '../config/env.js';
import { createPglite, PostgresDb, type Db } from './db.js';
import { runMigrations } from './migrate-runner.js';

let cached: Db | null = null;

/**
 * Production/dev database. Requires DATABASE_URL except in test runs, where
 * callers should use inMemoryDb() instead.
 */
export async function getDb(): Promise<Db> {
  if (cached) return cached;
  if (!env.databaseUrl) {
    throw new Error('DATABASE_URL is required. See backend/.env.example for the connection format.');
  }
  cached = new PostgresDb(env.databaseUrl);
  await runMigrations(cached);
  return cached;
}

/** Fresh embedded PostgreSQL used by integration tests. */
export async function inMemoryDb(): Promise<Db> {
  const db = await createPglite();
  await runMigrations(db);
  return db;
}

export async function closeDb(): Promise<void> {
  if (!cached) return;
  await cached.close();
  cached = null;
}
