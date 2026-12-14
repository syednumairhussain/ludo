import 'dotenv/config';
import { getDb, closeDb } from './index.js';

async function main() {
  const db = await getDb();
  console.log('Database is up to date.');
  await closeDb();
  await db.close().catch(() => undefined);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
