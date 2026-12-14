import 'dotenv/config';
import { createServer } from 'node:http';
import { getDb, closeDb } from './db/index.js';
import { env } from './config/env.js';
import { buildApp } from './http/app.js';
import { attachRealtime } from './realtime/gateway.js';
import { ensureAdmin } from './services/seed.js';

async function main() {
  const db = await getDb();
  await ensureAdmin(db);

  const httpServer = createServer();
  const realtime = await attachRealtime(httpServer, db);
  const app = buildApp(db, realtime.service);
  httpServer.on('request', app);

  httpServer.listen(env.port, () => {
    console.log(`Ludo API listening on http://localhost:${env.port}`);
    console.log(`Admin console: http://localhost:${env.port}/admin/`);
  });

  const shutdown = async (signal: string) => {
    console.log(`\n${signal} received, shutting down`);
    realtime.io.close();
    httpServer.close();
    await closeDb();
    process.exit(0);
  };
  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((error) => {
  console.error('Fatal startup error', error);
  process.exit(1);
});
