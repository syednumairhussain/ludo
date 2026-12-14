-- Ludo initial schema.
-- Compatible with PostgreSQL 14+ and the embedded PGlite test database.

create table if not exists schema_migrations (
  id text primary key,
  applied_at timestamptz not null default now()
);

create table if not exists users (
  id text primary key,
  email text,
  username text not null,
  password_hash text,
  display_name text not null,
  role text not null default 'player' check (role in ('player', 'admin')),
  is_guest boolean not null default false,
  is_banned boolean not null default false,
  ban_reason text,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz
);

create unique index if not exists users_username_lower_idx on users (lower(username));
create unique index if not exists users_email_lower_idx on users (lower(email)) where email is not null;

create table if not exists profiles (
  user_id text primary key references users(id) on delete cascade,
  avatar text not null default 'avatar_1',
  bio text not null default '',
  country text,
  games_played integer not null default 0,
  games_won integer not null default 0,
  tokens_captured integer not null default 0,
  current_streak integer not null default 0,
  best_streak integer not null default 0,
  updated_at timestamptz not null default now()
);

create index if not exists profiles_leaderboard_idx on profiles (games_won desc, games_played desc);

create table if not exists user_settings (
  user_id text primary key references users(id) on delete cascade,
  sound_enabled boolean not null default true,
  music_enabled boolean not null default false,
  haptics_enabled boolean not null default true,
  theme text not null default 'system' check (theme in ('light', 'dark', 'system')),
  language text not null default 'en',
  notifications_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);

create table if not exists refresh_tokens (
  id text primary key,
  user_id text not null references users(id) on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  user_agent text,
  created_at timestamptz not null default now()
);

create index if not exists refresh_tokens_user_idx on refresh_tokens (user_id);

create table if not exists friends (
  id text primary key,
  requester_id text not null references users(id) on delete cascade,
  addressee_id text not null references users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint friends_distinct check (requester_id <> addressee_id),
  unique (requester_id, addressee_id)
);

create index if not exists friends_addressee_idx on friends (addressee_id, status);

create table if not exists rooms (
  id text primary key,
  code text not null unique,
  mode integer not null check (mode in (4, 6)),
  visibility text not null default 'private' check (visibility in ('private', 'public')),
  status text not null default 'waiting' check (status in ('waiting', 'active', 'finished', 'closed')),
  host_id text not null references users(id) on delete cascade,
  max_players integer not null,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  finished_at timestamptz
);

create index if not exists rooms_status_idx on rooms (status, created_at desc);

create table if not exists room_seats (
  room_id text not null references rooms(id) on delete cascade,
  seat integer not null,
  user_id text references users(id) on delete cascade,
  name text not null,
  is_ai boolean not null default false,
  difficulty text,
  ready boolean not null default false,
  primary key (room_id, seat)
);

create table if not exists games (
  id text primary key,
  room_id text references rooms(id) on delete set null,
  mode integer not null check (mode in (4, 6)),
  status text not null default 'active' check (status in ('active', 'finished', 'abandoned')),
  state jsonb not null,
  seq integer not null default 0,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  finished_at timestamptz
);

create index if not exists games_status_idx on games (status, updated_at desc);
create index if not exists games_room_idx on games (room_id);

create table if not exists game_players (
  game_id text not null references games(id) on delete cascade,
  user_id text references users(id) on delete set null,
  seat integer not null,
  name text not null,
  is_ai boolean not null default false,
  difficulty text,
  color text not null,
  result_rank integer,
  tokens_home integer not null default 0,
  captures integer not null default 0,
  turns_taken integer not null default 0,
  primary key (game_id, seat)
);

create index if not exists game_players_user_idx on game_players (user_id);

create table if not exists moves (
  id bigserial primary key,
  game_id text not null references games(id) on delete cascade,
  seq integer not null,
  seat integer not null,
  user_id text,
  type text not null check (type in ('roll', 'move', 'auto', 'forfeit')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (game_id, seq)
);

create index if not exists moves_game_idx on moves (game_id, seq);

create table if not exists turns (
  id bigserial primary key,
  game_id text not null references games(id) on delete cascade,
  turn_number integer not null,
  seat integer not null,
  user_id text,
  dice integer,
  token integer,
  from_pos integer,
  to_pos integer,
  captured integer not null default 0,
  created_at timestamptz not null default now(),
  unique (game_id, turn_number)
);

create table if not exists game_results (
  game_id text primary key references games(id) on delete cascade,
  mode integer not null,
  winner_id text,
  rankings jsonb not null,
  player_count integer not null,
  duration_seconds integer not null default 0,
  finished_at timestamptz not null default now()
);

create index if not exists game_results_winner_idx on game_results (winner_id);

create table if not exists reports (
  id text primary key,
  reporter_id text not null references users(id) on delete cascade,
  reported_id text not null references users(id) on delete cascade,
  reason text not null,
  details text not null default '',
  status text not null default 'open' check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by text references users(id) on delete set null
);

create index if not exists reports_status_idx on reports (status, created_at desc);

create table if not exists notifications (
  id text primary key,
  user_id text not null references users(id) on delete cascade,
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists notifications_user_idx on notifications (user_id, created_at desc);

create table if not exists app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by text
);

insert into app_settings (key, value)
values
  ('ai.default_difficulty', '"medium"'::jsonb),
  ('rules.three_sixes_forfeit', 'true'::jsonb),
  ('rules.extra_turn_on_capture', 'true'::jsonb),
  ('maintenance.enabled', 'false'::jsonb)
on conflict (key) do nothing;
