import 'dotenv/config';
import { getDb, closeDb } from './index.js';
import { ensureAdmin } from '../services/seed.js';

async function main() {
  const db = await getDb();
  await ensureAdmin(db);
  console.log('Seed complete.');
  await closeDb();
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
