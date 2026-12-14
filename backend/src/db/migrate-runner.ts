import { readdir, readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import type { Db } from './db.js';

/** Applies every pending SQL migration exactly once, in filename order. */
export async function runMigrations(db: Db, migrationsDir = resolve(process.cwd(), 'migrations')): Promise<string[]> {
  await db.exec(`
    create table if not exists schema_migrations (
      id text primary key,
      applied_at timestamptz not null default now()
    );
  `);

  const files = (await readdir(migrationsDir))
    .filter((name) => name.endsWith('.sql'))
    .sort((a, b) => a.localeCompare(b));

  const applied: string[] = [];
  for (const file of files) {
    const existing = await db.query('select 1 from schema_migrations where id = $1', [file]);
    if (existing.rows.length > 0) continue;
    const sql = await readFile(resolve(migrationsDir, file), 'utf8');
    await db.transaction(async (tx) => {
      await tx.exec(sql);
      await tx.query('insert into schema_migrations (id) values ($1)', [file]);
    });
    applied.push(file);
  }
  return applied;
}
