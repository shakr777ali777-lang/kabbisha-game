-- Kabbisha Supabase schema
-- Run in Supabase SQL Editor. Never put service_role in the browser.
create extension if not exists pgcrypto;

create table if not exists public.players (
  id uuid primary key default gen_random_uuid(),
  username text not null,
  username_normalized text generated always as (lower(trim(username))) stored,
  email text,
  country text not null default 'LB',
  created_at timestamptz not null default now(),
  constraint username_length check (char_length(username) between 3 and 16),
  constraint username_format check (username ~ '^[[:alnum:]_-]+$')
);
create unique index if not exists players_username_unique on public.players(username_normalized);

create table if not exists public.scores (
  id uuid primary key default gen_random_uuid(),
  player_id uuid references public.players(id) on delete cascade,
  username text not null,
  country text not null default 'LB',
  score integer not null default 0,
  best_cps numeric(6,2) not null default 0,
  stage integer not null default 10,
  is_suspicious boolean not null default true,
  verification_status text not null default 'pending',
  run_nonce uuid,
  played_on date not null default current_date,
  created_at timestamptz not null default now(),
  constraint score_nonnegative check (score >= 0),
  constraint cps_reasonable check (best_cps between 0 and 30),
  constraint stage_range check (stage between 1 and 10)
);
create index if not exists scores_global_idx on public.scores(is_suspicious, verification_status, score desc);
create index if not exists scores_daily_idx on public.scores(played_on, score desc);
create index if not exists scores_country_idx on public.scores(country, score desc);

create table if not exists public.challenges (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  creator_player_id uuid references public.players(id),
  creator_username text not null,
  invitee_username text,
  time_seconds integer not null default 12,
  target integer not null default 30,
  stake integer not null default 0,
  creator_taps integer,
  invitee_taps integer,
  creator_verified boolean not null default false,
  invitee_verified boolean not null default false,
  status text not null default 'open',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days'
);

create table if not exists public.daily_runs (
  id uuid primary key default gen_random_uuid(),
  player_id uuid references public.players(id) on delete cascade,
  challenge_date date not null default current_date,
  taps integer not null default 0,
  cps numeric(6,2) not null default 0,
  is_verified boolean not null default false,
  created_at timestamptz not null default now(),
  unique(player_id, challenge_date)
);

alter table public.players enable row level security;
alter table public.scores enable row level security;
alter table public.challenges enable row level security;
alter table public.daily_runs enable row level security;

-- Public reads are intentionally narrow. Writes should move to an Edge Function in production.
drop policy if exists "public can read clean scores" on public.scores;
create policy "public can read clean scores" on public.scores for select using (is_suspicious = false and verification_status = 'verified');

drop policy if exists "public can read players" on public.players;
create policy "public can read players" on public.players for select using (true);

drop policy if exists "public can read open challenges" on public.challenges;
create policy "public can read open challenges" on public.challenges for select using (status = 'open' and expires_at > now());

-- Do not add an anonymous insert policy for official scores until a server-side verifier exists.
-- Recommended Edge Function flow:
-- 1. Issue a one-time run_nonce.
-- 2. Validate server elapsed time, ordered hit events, target positions and rate limits.
-- 3. Insert score with is_suspicious=false and verification_status='verified' only after success.
