import type { Db } from '../db/db.js';
import { newId } from '../db/ids.js';
import { hashPassword } from '../auth/password.js';
import { conflict } from '../http/errors.js';

export interface UserRow {
  id: string;
  email: string | null;
  username: string;
  password_hash: string | null;
  display_name: string;
  role: 'player' | 'admin';
  is_guest: boolean;
  is_banned: boolean;
  ban_reason: string | null;
  created_at: string;
  last_seen_at: string | null;
}

export interface ProfileRow {
  avatar: string;
  bio: string;
  country: string | null;
  games_played: number;
  games_won: number;
  tokens_captured: number;
  current_streak: number;
  best_streak: number;
}

export interface PublicUser {
  id: string;
  email: string | null;
  username: string;
  displayName: string;
  role: 'player' | 'admin';
  isGuest: boolean;
  isBanned: boolean;
  createdAt: string;
  avatar: string;
  bio: string;
  country: string | null;
  stats: {
    gamesPlayed: number;
    gamesWon: number;
    tokensCaptured: number;
    currentStreak: number;
    bestStreak: number;
    winRate: number;
  };
}

const USER_SELECT = `
  select u.*, p.avatar, p.bio, p.country, p.games_played, p.games_won,
         p.tokens_captured, p.current_streak, p.best_streak
  from users u join profiles p on p.user_id = u.id
`;

export function toPublicUser(row: UserRow & Partial<ProfileRow>): PublicUser {
  const played = Number(row.games_played ?? 0);
  const won = Number(row.games_won ?? 0);
  return {
    id: row.id,
    email: row.email,
    username: row.username,
    displayName: row.display_name,
    role: row.role,
    isGuest: row.is_guest,
    isBanned: row.is_banned,
    createdAt: row.created_at,
    avatar: row.avatar ?? 'avatar_1',
    bio: row.bio ?? '',
    country: row.country ?? null,
    stats: {
      gamesPlayed: played,
      gamesWon: won,
      tokensCaptured: Number(row.tokens_captured ?? 0),
      currentStreak: Number(row.current_streak ?? 0),
      bestStreak: Number(row.best_streak ?? 0),
      winRate: played > 0 ? Math.round((won / played) * 1000) / 10 : 0,
    },
  };
}

export async function findUserById(db: Db, id: string): Promise<(UserRow & ProfileRow) | null> {
  const result = await db.query<UserRow & ProfileRow>(`${USER_SELECT} where u.id = $1`, [id]);
  return result.rows[0] ?? null;
}

export async function findUserByIdentifier(db: Db, identifier: string): Promise<UserRow | null> {
  const result = await db.query<UserRow>(
    'select * from users where lower(email) = lower($1) or lower(username) = lower($1) limit 1',
    [identifier],
  );
  return result.rows[0] ?? null;
}

export async function usernameTaken(db: Db, username: string): Promise<boolean> {
  const result = await db.query('select 1 from users where lower(username) = lower($1)', [username]);
  return result.rows.length > 0;
}

export async function emailTaken(db: Db, email: string): Promise<boolean> {
  const result = await db.query('select 1 from users where lower(email) = lower($1)', [email]);
  return result.rows.length > 0;
}

export interface CreateAccountInput {
  email?: string | null;
  username: string;
  displayName: string;
  password?: string;
  isGuest?: boolean;
  role?: 'player' | 'admin';
}

export async function createAccount(db: Db, input: CreateAccountInput): Promise<string> {
  if (await usernameTaken(db, input.username)) throw conflict('That username is already taken');
  if (input.email && (await emailTaken(db, input.email))) throw conflict('That email is already registered');

  const id = newId();
  const passwordHash = input.password ? await hashPassword(input.password) : null;
  await db.transaction(async (tx) => {
    await tx.query(
      `insert into users (id, email, username, password_hash, display_name, is_guest, role)
       values ($1, $2, $3, $4, $5, $6, $7)`,
      [
        id,
        input.email ? input.email.toLowerCase() : null,
        input.username,
        passwordHash,
        input.displayName,
        Boolean(input.isGuest),
        input.role ?? 'player',
      ],
    );
    await tx.query('insert into profiles (user_id) values ($1)', [id]);
    await tx.query('insert into user_settings (user_id) values ($1)', [id]);
  });
  return id;
}

/** Creates a short, readable guest name such as Guest4821. */
export async function createGuest(db: Db, displayName?: string): Promise<string> {
  for (let attempt = 0; attempt < 8; attempt++) {
    const suffix = Math.floor(1000 + Math.random() * 9000);
    const username = `guest${suffix}${attempt > 0 ? attempt : ''}`;
    if (await usernameTaken(db, username)) continue;
    return createAccount(db, {
      username,
      displayName: displayName?.trim() || `Guest ${suffix}`,
      isGuest: true,
    });
  }
  throw conflict('Could not allocate a guest account, please try again');
}

export async function touchLastSeen(db: Db, userId: string): Promise<void> {
  await db.query('update users set last_seen_at = now() where id = $1', [userId]);
}

export async function listLeaderboard(
  db: Db,
  limit: number,
  offset: number,
): Promise<Array<PublicUser & { rank: number }>> {
  const result = await db.query<UserRow & ProfileRow>(
    `${USER_SELECT}
     where u.is_banned = false and u.role = 'player' and p.games_played > 0
     order by p.games_won desc, p.games_played desc, p.best_streak desc, u.created_at asc
     limit $1 offset $2`,
    [limit, offset],
  );
  return result.rows.map((row, index) => ({ ...toPublicUser(row), rank: offset + index + 1 }));
}
