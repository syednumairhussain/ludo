import pg from 'pg';
import { PGlite } from '@electric-sql/pglite';

export interface QueryResult<T = Record<string, unknown>> {
  rows: T[];
  rowCount: number;
}

/**
 * Tiny database abstraction shared by production PostgreSQL and the embedded
 * PGlite instance used by the automated test-suite. Keeping the surface small
 * (query/exec/transaction) means the repositories never depend on a driver.
 */
export interface Db {
  query<T = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<QueryResult<T>>;
  exec(sql: string): Promise<void>;
  transaction<T>(fn: (tx: Db) => Promise<T>): Promise<T>;
  close(): Promise<void>;
}

type Queryable = {
  query(sql: string, params?: unknown[]): Promise<{ rows: unknown[]; rowCount?: number | null }>;
};

class QueryDb implements Db {
  constructor(protected readonly client: Queryable) {}

  async query<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<QueryResult<T>> {
    const result = await this.client.query(sql, params);
    const rows = result.rows as T[];
    return { rows, rowCount: result.rowCount ?? rows.length };
  }

  async exec(sql: string): Promise<void> {
    await this.client.query(sql);
  }

  async transaction<T>(fn: (tx: Db) => Promise<T>): Promise<T> {
    await this.client.query('BEGIN');
    try {
      const result = await fn(this);
      await this.client.query('COMMIT');
      return result;
    } catch (error) {
      await this.client.query('ROLLBACK');
      throw error;
    }
  }

  async close(): Promise<void> {
    // Owned by the pool/instance wrapper.
  }
}

export class PostgresDb extends QueryDb {
  private readonly pool: pg.Pool;

  constructor(connectionString: string) {
    const pool = new pg.Pool({
      connectionString,
      max: 15,
      idleTimeoutMillis: 30_000,
      connectionTimeoutMillis: 10_000,
      ssl: connectionString.includes('sslmode=require') ? { rejectUnauthorized: false } : undefined,
    });
    super(pool as unknown as Queryable);
    this.pool = pool;
  }

  override async transaction<T>(fn: (tx: Db) => Promise<T>): Promise<T> {
    const client = await this.pool.connect();
    const tx = new QueryDb(client as unknown as Queryable);
    try {
      await client.query('BEGIN');
      const result = await fn(tx);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }

  override async close(): Promise<void> {
    await this.pool.end();
  }
}

export class PgliteDb implements Db {
  constructor(private readonly db: PGlite) {}

  async query<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<QueryResult<T>> {
    const result = await this.db.query<T>(sql, params as never[]);
    const rows = result.rows as T[];
    return { rows, rowCount: result.affectedRows ?? rows.length };
  }

  async exec(sql: string): Promise<void> {
    await this.db.exec(sql);
  }

  async transaction<T>(fn: (tx: Db) => Promise<T>): Promise<T> {
    let result!: T;
    await this.db.transaction(async (tx) => {
      result = await fn(new PgliteDb(tx as unknown as PGlite));
    });
    return result;
  }

  async close(): Promise<void> {
    await this.db.close();
  }
}

export async function createPglite(): Promise<PgliteDb> {
  const db = new PGlite('memory://');
  await db.waitReady;
  return new PgliteDb(db);
}
