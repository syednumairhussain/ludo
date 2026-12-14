import { env } from '../config/env.js';
import type { Db } from '../db/db.js';
import { createAccount, findUserByIdentifier, usernameTaken } from './users.js';

/**
 * Creates or promotes the configured administrator account. Password changes
 * are intentionally not automated: rotate the password through the auth flow
 * or a one-off script, not on every boot.
 */
export async function ensureAdmin(db: Db): Promise<void> {
  if (!env.adminEmail || !env.adminPassword) {
    console.warn('ADMIN_EMAIL / ADMIN_PASSWORD not set; admin console login is unavailable.');
    return;
  }
  const existing = await findUserByIdentifier(db, env.adminEmail);
  if (existing) {
    if (existing.role !== 'admin') {
      await db.query(`update users set role = 'admin' where id = $1`, [existing.id]);
      console.log(`Promoted ${env.adminEmail} to administrator.`);
    }
    return;
  }

  const base = env.adminEmail.split('@')[0].replace(/[^A-Za-z0-9_]/g, '').slice(0, 16) || 'admin';
  let username = base;
  let suffix = 1;
  while (await usernameTaken(db, username)) {
    username = `${base}${suffix++}`;
  }
  await createAccount(db, {
    email: env.adminEmail,
    username,
    displayName: 'Administrator',
    password: env.adminPassword,
    role: 'admin',
  });
  console.log(`Created administrator account ${env.adminEmail} (${username}).`);
}
