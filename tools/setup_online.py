"""Sets up the online server (Supabase) from the GitHub build, so nobody has to click around.
Needs one secret: SUPABASE_ACCESS_TOKEN (Supabase > Account > Access Tokens).
It finds the first project on the account, turns on sign-in without email,
creates the tables and their rules, and writes Sources/OnlineConfig.swift for the app.
"""
import json
import os
import sys
import urllib.request

TOKEN = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
API = "https://api.supabase.com/v1"

SCHEMA = """
create table if not exists public.players (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (char_length(username) between 2 and 20),
  collection_value numeric not null default 0,
  tycoon_net_worth numeric not null default 0,
  packs_opened int not null default 0,
  showcase jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.players enable row level security;
drop policy if exists "players are public" on public.players;
create policy "players are public" on public.players for select using (true);
drop policy if exists "make my player" on public.players;
create policy "make my player" on public.players for insert with check (auth.uid() = id);
drop policy if exists "update my player" on public.players;
create policy "update my player" on public.players for update using (auth.uid() = id);

create table if not exists public.friends (
  player_id uuid not null references public.players on delete cascade,
  friend_id uuid not null references public.players on delete cascade,
  created_at timestamptz not null default now(),
  primary key (player_id, friend_id)
);
alter table public.friends enable row level security;
drop policy if exists "see my friends" on public.friends;
create policy "see my friends" on public.friends for select using (auth.uid() = player_id or auth.uid() = friend_id);
drop policy if exists "add a friend" on public.friends;
create policy "add a friend" on public.friends for insert with check (auth.uid() = player_id);
drop policy if exists "remove a friend" on public.friends;
create policy "remove a friend" on public.friends for delete using (auth.uid() = player_id);

create table if not exists public.trades (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.players on delete cascade,
  to_id uuid not null references public.players on delete cascade,
  offer jsonb not null default '[]'::jsonb,
  request jsonb not null default '[]'::jsonb,
  status text not null default 'pending',
  settled boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.trades enable row level security;
drop policy if exists "see my trades" on public.trades;
create policy "see my trades" on public.trades for select using (auth.uid() = from_id or auth.uid() = to_id);
drop policy if exists "start a trade" on public.trades;
create policy "start a trade" on public.trades for insert with check (auth.uid() = from_id);
drop policy if exists "answer a trade" on public.trades;
create policy "answer a trade" on public.trades for update using (auth.uid() = from_id or auth.uid() = to_id);

-- Weekly race: Tycoon net worth growth since Monday
alter table public.players add column if not exists race_week text not null default '';
alter table public.players add column if not exists race_base numeric not null default 0;
alter table public.players add column if not exists race_gain numeric not null default 0;
alter table public.players add column if not exists last_week text not null default '';
alter table public.players add column if not exists last_gain numeric not null default 0;
alter table public.players add column if not exists wishlist jsonb not null default '[]'::jsonb;
-- Home Screen widget: each player's newest and best pull
alter table public.players add column if not exists latest_pull jsonb;
alter table public.players add column if not exists best_pull jsonb;

-- Pack battles: same packs, higher total takes every card
create table if not exists public.battles (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.players on delete cascade,
  to_id uuid not null references public.players on delete cascade,
  set_id text not null,
  set_name text not null,
  pack_price numeric not null,
  pack_image text not null default '',
  count int not null default 1,
  status text not null default 'open',
  from_cards jsonb not null default '[]'::jsonb,
  from_value numeric not null default 0,
  to_cards jsonb not null default '[]'::jsonb,
  to_value numeric not null default 0,
  winner uuid,
  settled boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.battles enable row level security;
drop policy if exists "see my battles" on public.battles;
create policy "see my battles" on public.battles for select using (auth.uid() = from_id or auth.uid() = to_id);
drop policy if exists "start a battle" on public.battles;
create policy "start a battle" on public.battles for insert with check (auth.uid() = from_id);
drop policy if exists "play a battle" on public.battles;
create policy "play a battle" on public.battles for update using (auth.uid() = from_id or auth.uid() = to_id);

-- Trade-up ladders: same choices for both, prices hidden, best total wins
create table if not exists public.ladders (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.players on delete cascade,
  to_id uuid not null references public.players on delete cascade,
  starter jsonb not null,
  steps jsonb not null,
  status text not null default 'open',
  from_picks jsonb,
  from_score numeric not null default 0,
  to_picks jsonb,
  to_score numeric not null default 0,
  winner uuid,
  settled boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.ladders enable row level security;
drop policy if exists "see my ladders" on public.ladders;
create policy "see my ladders" on public.ladders for select using (auth.uid() = from_id or auth.uid() = to_id);
drop policy if exists "start a ladder" on public.ladders;
create policy "start a ladder" on public.ladders for insert with check (auth.uid() = from_id);
drop policy if exists "play a ladder" on public.ladders;
create policy "play a ladder" on public.ladders for update using (auth.uid() = from_id or auth.uid() = to_id);

-- Display shelf: your best slabs on your profile
alter table public.players add column if not exists shelf jsonb not null default '[]'::jsonb;

-- Live pull feed: big pulls, seen by you and your friends
create table if not exists public.feed (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.players on delete cascade,
  item jsonb not null,
  value numeric not null default 0,
  source text not null default '',
  created_at timestamptz not null default now()
);
alter table public.feed enable row level security;
drop policy if exists "see friends pulls" on public.feed;
create policy "see friends pulls" on public.feed for select using (
  player_id = auth.uid() or exists (
    select 1 from public.friends f
    where (f.player_id = auth.uid() and f.friend_id = feed.player_id)
       or (f.friend_id = auth.uid() and f.player_id = feed.player_id)));
drop policy if exists "post my pulls" on public.feed;
create policy "post my pulls" on public.feed for insert with check (auth.uid() = player_id);

create table if not exists public.reactions (
  feed_id uuid not null references public.feed on delete cascade,
  player_id uuid not null references public.players on delete cascade,
  emoji text not null,
  created_at timestamptz not null default now(),
  primary key (feed_id, player_id, emoji)
);
alter table public.reactions enable row level security;
drop policy if exists "see reactions" on public.reactions;
create policy "see reactions" on public.reactions for select using (true);
drop policy if exists "react" on public.reactions;
create policy "react" on public.reactions for insert with check (auth.uid() = player_id);
drop policy if exists "unreact" on public.reactions;
create policy "unreact" on public.reactions for delete using (auth.uid() = player_id);

-- Gifts: a card with a note, opened by the other player
create table if not exists public.gifts (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.players on delete cascade,
  to_id uuid not null references public.players on delete cascade,
  item jsonb not null,
  note text not null default '',
  opened boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.gifts enable row level security;
drop policy if exists "see my gifts" on public.gifts;
create policy "see my gifts" on public.gifts for select using (auth.uid() = from_id or auth.uid() = to_id);
drop policy if exists "send a gift" on public.gifts;
create policy "send a gift" on public.gifts for insert with check (auth.uid() = from_id);
drop policy if exists "open a gift" on public.gifts;
create policy "open a gift" on public.gifts for update using (auth.uid() = to_id);

-- Live pack battles: both rip at the same time
create table if not exists public.live_battles (
  id uuid primary key default gen_random_uuid(),
  host_id uuid not null references public.players on delete cascade,
  guest_id uuid not null references public.players on delete cascade,
  set_id text not null,
  set_name text not null,
  pack_price numeric not null,
  count int not null default 1,
  status text not null default 'waiting',
  host_cards jsonb not null default '[]'::jsonb,
  guest_cards jsonb not null default '[]'::jsonb,
  host_value numeric not null default 0,
  guest_value numeric not null default 0,
  start_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.live_battles enable row level security;
drop policy if exists "see my live battles" on public.live_battles;
create policy "see my live battles" on public.live_battles for select using (auth.uid() = host_id or auth.uid() = guest_id);
drop policy if exists "host a live battle" on public.live_battles;
create policy "host a live battle" on public.live_battles for insert with check (auth.uid() = host_id);
drop policy if exists "play a live battle" on public.live_battles;
create policy "play a live battle" on public.live_battles for update using (auth.uid() = host_id or auth.uid() = guest_id);

-- Admin (username Brenden): sees everything, can hide or remove players, runs events
alter table public.players add column if not exists hidden boolean not null default false;
alter table public.players add column if not exists updated_at timestamptz not null default now();
do $$ begin
  create unique index if not exists players_username_lower on public.players (lower(username));
exception when others then raise notice 'usernames differ only by capitals; skipping index';
end $$;
create or replace function public.is_admin() returns boolean
  language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.players where id = auth.uid() and lower(username) = 'brenden');
$f$;
drop policy if exists "admin edits players" on public.players;
create policy "admin edits players" on public.players for update using (public.is_admin());
drop policy if exists "admin removes players" on public.players;
create policy "admin removes players" on public.players for delete using (public.is_admin());
drop policy if exists "admin sees feed" on public.feed;
create policy "admin sees feed" on public.feed for select using (public.is_admin());
drop policy if exists "admin sees trades" on public.trades;
create policy "admin sees trades" on public.trades for select using (public.is_admin());
drop policy if exists "admin sees gifts" on public.gifts;
create policy "admin sees gifts" on public.gifts for select using (public.is_admin());
drop policy if exists "admin sees battles" on public.battles;
create policy "admin sees battles" on public.battles for select using (public.is_admin());
drop policy if exists "admin sees live battles" on public.live_battles;
create policy "admin sees live battles" on public.live_battles for select using (public.is_admin());
drop policy if exists "admin sees ladders" on public.ladders;
create policy "admin sees ladders" on public.ladders for select using (public.is_admin());

-- Gifts can also be money (from the admin)
alter table public.gifts alter column item drop not null;
alter table public.gifts add column if not exists money numeric not null default 0;
alter table public.gifts add column if not exists money_kind text not null default '';

-- Events: announcements, luck boosts, free pack drops, daily challenges
create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  kind text not null,
  title text not null default '',
  message text not null default '',
  data jsonb not null default '{}'::jsonb,
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null default now() + interval '1 day',
  created_at timestamptz not null default now()
);
alter table public.events enable row level security;
drop policy if exists "everyone sees events" on public.events;
create policy "everyone sees events" on public.events for select using (true);
drop policy if exists "admin makes events" on public.events;
create policy "admin makes events" on public.events for insert with check (public.is_admin());
drop policy if exists "admin edits events" on public.events;
create policy "admin edits events" on public.events for update using (public.is_admin());
drop policy if exists "admin removes events" on public.events;
create policy "admin removes events" on public.events for delete using (public.is_admin());

-- Cloud saves: a copy of each player's whole save (packs, collection, Tycoon, achievements...),
-- so a new phone can get everything back. Only the player and the admin can read it.
create table if not exists public.saves (
  player_id uuid primary key references public.players on delete cascade,
  data text not null default '',
  size int not null default 0,
  restore_ready boolean not null default false,
  restore_from text not null default '',
  updated_at timestamptz not null default now()
);
alter table public.saves enable row level security;
drop policy if exists "see my save" on public.saves;
create policy "see my save" on public.saves for select using (auth.uid() = player_id or public.is_admin());
drop policy if exists "make my save" on public.saves;
create policy "make my save" on public.saves for insert with check (auth.uid() = player_id and not restore_ready);
-- while moved data waits to be restored, the phone can't overwrite it
drop policy if exists "update my save" on public.saves;
create policy "update my save" on public.saves for update
  using (auth.uid() = player_id and not restore_ready) with check (auth.uid() = player_id and not restore_ready);

-- The phone calls this after it restored moved data
create or replace function public.finish_restore() returns void
  language sql security definer set search_path = public as $f$
  update public.saves set restore_ready = false, restore_from = '' where player_id = auth.uid();
$f$;
grant execute on function public.finish_restore() to authenticated;

-- Only the admin can rename someone to Brenden
create or replace function public.protect_admin_name() returns trigger
  language plpgsql security definer set search_path = public as $f$
begin
  if lower(new.username) = 'brenden' and lower(coalesce(old.username, '')) <> 'brenden' and not public.is_admin()
     and coalesce(current_setting('slab.moving', true), '') <> '1' then
    raise exception 'That username is taken.';
  end if;
  return new;
end $f$;
drop trigger if exists protect_admin_name on public.players;
create trigger protect_admin_name before update of username on public.players
  for each row execute function public.protect_admin_name();

-- Moving a player into another account: used by the admin tool and by "Sign back in" with a PIN.
-- The save, stats, showcase, friends, feed, reactions, trades, gifts, battles and the PIN all move over,
-- then the old account is removed. Only these functions can call it.
create table if not exists public.player_pins (
  player_id uuid primary key references public.players on delete cascade,
  pin_hash text not null,
  set_at timestamptz not null default now()
);
-- no rules on purpose: nobody can read the PINs, only the functions below
alter table public.player_pins enable row level security;
create table if not exists public.pin_tries (
  username text not null,
  tried_at timestamptz not null default now()
);
alter table public.pin_tries enable row level security;
create index if not exists pin_tries_name on public.pin_tries (username, tried_at);
create extension if not exists pgcrypto with schema extensions;

create or replace function public.move_player(old_id uuid, new_id uuid, take_name boolean)
  returns boolean language plpgsql security definer set search_path = public, auth as $f$
declare
  old_p public.players;
  new_p public.players;
  cols text;
  had_save boolean;
begin
  select * into old_p from public.players where id = old_id;
  select * into new_p from public.players where id = new_id;
  if old_p.id is null or new_p.id is null or old_p.id = new_p.id then raise exception 'Pick two different players.'; end if;

  -- the save: waits on the new phone until it restores it
  select exists (select 1 from public.saves where player_id = old_p.id) into had_save;
  insert into public.saves (player_id, data, size, restore_ready, restore_from, updated_at)
    select new_p.id, s.data, s.size, true, old_p.username, now() from public.saves s where s.player_id = old_p.id
  on conflict (player_id) do update set data = excluded.data, size = excluded.size, restore_ready = true,
    restore_from = excluded.restore_from, updated_at = now();

  -- stats, showcase, shelf, pulls... every column except who they are
  select string_agg(format('%I = o.%I', column_name, column_name), ', ') into cols
    from information_schema.columns
    where table_schema = 'public' and table_name = 'players' and column_name not in ('id', 'username', 'hidden', 'updated_at');
  execute format('update public.players n set %s from public.players o where o.id = $1 and n.id = $2', cols)
    using old_p.id, new_p.id;

  -- friends (skipping ones they already share, and a friendship between the two accounts)
  delete from public.friends f where
    (f.player_id = old_p.id and (f.friend_id = new_p.id or exists (select 1 from public.friends g where g.player_id = new_p.id and g.friend_id = f.friend_id)))
    or (f.friend_id = old_p.id and (f.player_id = new_p.id or exists (select 1 from public.friends g where g.friend_id = new_p.id and g.player_id = f.player_id)));
  update public.friends set player_id = new_p.id where player_id = old_p.id;
  update public.friends set friend_id = new_p.id where friend_id = old_p.id;

  -- feed, reactions, trades, gifts, battles
  update public.feed set player_id = new_p.id where player_id = old_p.id;
  delete from public.reactions r where r.player_id = old_p.id
    and exists (select 1 from public.reactions q where q.player_id = new_p.id and q.feed_id = r.feed_id);
  update public.reactions set player_id = new_p.id where player_id = old_p.id;
  update public.trades set from_id = new_p.id where from_id = old_p.id;
  update public.trades set to_id = new_p.id where to_id = old_p.id;
  update public.gifts set from_id = new_p.id where from_id = old_p.id;
  update public.gifts set to_id = new_p.id where to_id = old_p.id;
  update public.battles set from_id = new_p.id where from_id = old_p.id;
  update public.battles set to_id = new_p.id where to_id = old_p.id;
  update public.ladders set from_id = new_p.id where from_id = old_p.id;
  update public.ladders set to_id = new_p.id where to_id = old_p.id;
  update public.live_battles set host_id = new_p.id where host_id = old_p.id;
  update public.live_battles set guest_id = new_p.id where guest_id = old_p.id;
  update public.shared_binders set owner_id = new_p.id where owner_id = old_p.id and partner_id <> new_p.id;
  update public.shared_binders set partner_id = new_p.id where partner_id = old_p.id and owner_id <> new_p.id;
  update public.shared_slots set player_id = new_p.id where player_id = old_p.id;

  -- the PIN comes along
  insert into public.player_pins (player_id, pin_hash, set_at)
    select new_p.id, p.pin_hash, p.set_at from public.player_pins p where p.player_id = old_p.id
  on conflict (player_id) do update set pin_hash = excluded.pin_hash, set_at = excluded.set_at;

  -- the old account goes, and the new one can take its name (even Brenden's: this is the same person)
  delete from auth.users where id = old_p.id;
  delete from public.players where id = old_p.id;
  if take_name then
    perform set_config('slab.moving', '1', true);
    update public.players set username = old_p.username where id = new_p.id;
    perform set_config('slab.moving', '', true);
  end if;
  return had_save;
end $f$;
revoke all on function public.move_player(uuid, uuid, boolean) from public, anon, authenticated;

-- Admin: move everything from one player to another (for a new phone), then remove the old account.
create or replace function public.admin_transfer(from_name text, to_name text, keep_old_name boolean default true)
  returns text language plpgsql security definer set search_path = public, auth as $f$
declare
  old_p public.players;
  new_p public.players;
  had_save boolean;
begin
  if not public.is_admin() then raise exception 'Only the admin can do that.'; end if;
  select * into old_p from public.players where lower(username) = lower(trim(from_name));
  select * into new_p from public.players where lower(username) = lower(trim(to_name));
  if old_p.id is null then raise exception 'No player named %', from_name; end if;
  if new_p.id is null then raise exception 'No player named %', to_name; end if;
  if old_p.id = new_p.id then raise exception 'Pick two different players.'; end if;
  had_save := public.move_player(old_p.id, new_p.id, keep_old_name);
  return case when had_save
    then 'Moved everything to ' || case when keep_old_name then old_p.username else new_p.username end || '. Their phone will offer to restore it.'
    else 'Moved stats and friends. ' || old_p.username || ' had no cloud save, so their cards couldn''t come along.' end;
end $f$;
grant execute on function public.admin_transfer(text, text, boolean) to authenticated;

-- A 4-digit PIN, so a fresh copy of the app can sign back in to an account (the PIN is stored scrambled)
create or replace function public.set_pin(pin text) returns void
  language plpgsql security definer set search_path = public, extensions as $f$
begin
  if auth.uid() is null or not exists (select 1 from public.players where id = auth.uid()) then
    raise exception 'Pick a username first.';
  end if;
  if pin !~ '^[0-9]{4}$' then raise exception 'The PIN is 4 numbers.'; end if;
  insert into public.player_pins (player_id, pin_hash) values (auth.uid(), extensions.crypt(pin, extensions.gen_salt('bf')))
  on conflict (player_id) do update set pin_hash = excluded.pin_hash, set_at = now();
end $f$;
grant execute on function public.set_pin(text) to authenticated;

create or replace function public.has_pin() returns boolean
  language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.player_pins where player_id = auth.uid());
$f$;
grant execute on function public.has_pin() to authenticated;

-- Sign back in: the right username and PIN move that account into this copy of the app.
-- 5 wrong tries for a username locks it for an hour. Answers "ok..." or what went wrong
-- (not an error, so the wrong try is still counted).
create or replace function public.reclaim_account(name text, pin text) returns text
  language plpgsql security definer set search_path = public, auth, extensions as $f$
declare
  me uuid := auth.uid();
  key text := lower(trim(name));
  old_p public.players;
  hash text;
  tries int;
  had_save boolean;
begin
  if me is null then return 'Couldn''t reach your account. Try again.'; end if;
  select count(*) into tries from public.pin_tries where username = key and tried_at > now() - interval '1 hour';
  if tries >= 5 then return 'Too many wrong tries. Wait an hour, then try again.'; end if;
  select * into old_p from public.players where lower(username) = key;
  if old_p.id is not null then select p.pin_hash into hash from public.player_pins p where p.player_id = old_p.id; end if;
  if old_p.id is not null and hash is null then
    return 'That account never set a PIN. Ask Brenden to move it with the admin tool.';
  end if;
  if old_p.id is null or extensions.crypt(pin, hash) <> hash then
    insert into public.pin_tries (username) values (key);
    return 'That username and PIN don''t match.';
  end if;
  if old_p.id = me then return 'ok'; end if;
  delete from public.pin_tries where username = key;
  -- this copy needs a player to move into (it gets the old name at the end)
  if not exists (select 1 from public.players where id = me) then
    insert into public.players (id, username) values (me, 'moving_' || substr(replace(me::text, '-', ''), 1, 12));
  end if;
  had_save := public.move_player(old_p.id, me, true);
  return case when had_save then 'ok save' else 'ok' end;
end $f$;
grant execute on function public.reclaim_account(text, text) to authenticated;

-- Shared binders: two friends fill one set together. Each spot remembers who found that card first.
create table if not exists public.shared_binders (
  id uuid primary key default gen_random_uuid(),
  set_id text not null,
  set_name text not null,
  owner_id uuid not null references public.players on delete cascade,
  partner_id uuid not null references public.players on delete cascade,
  accepted boolean not null default false,
  created_at timestamptz not null default now(),
  check (owner_id <> partner_id)
);
alter table public.shared_binders enable row level security;
drop policy if exists "see our binders" on public.shared_binders;
create policy "see our binders" on public.shared_binders for select using (auth.uid() = owner_id or auth.uid() = partner_id);
drop policy if exists "start a binder" on public.shared_binders;
create policy "start a binder" on public.shared_binders for insert with check (
  auth.uid() = owner_id and not accepted and exists (
    select 1 from public.friends f
    where (f.player_id = owner_id and f.friend_id = partner_id) or (f.player_id = partner_id and f.friend_id = owner_id)));
drop policy if exists "accept a binder" on public.shared_binders;
create policy "accept a binder" on public.shared_binders for update using (auth.uid() = partner_id) with check (auth.uid() = partner_id);
drop policy if exists "leave a binder" on public.shared_binders;
create policy "leave a binder" on public.shared_binders for delete using (auth.uid() = owner_id or auth.uid() = partner_id);

create table if not exists public.shared_slots (
  binder_id uuid not null references public.shared_binders on delete cascade,
  card_id text not null,
  player_id uuid not null references public.players on delete cascade,
  found_at timestamptz not null default now(),
  primary key (binder_id, card_id)
);
alter table public.shared_slots enable row level security;
drop policy if exists "see our spots" on public.shared_slots;
create policy "see our spots" on public.shared_slots for select using (
  exists (select 1 from public.shared_binders b where b.id = binder_id and (auth.uid() = b.owner_id or auth.uid() = b.partner_id)));

-- Adds your cards to a shared binder. Whoever found a card first keeps its spot.
create or replace function public.add_shared_cards(binder uuid, cards jsonb) returns int
  language plpgsql security definer set search_path = public as $f$
declare n int;
begin
  if not exists (select 1 from public.shared_binders b
                 where b.id = binder and b.accepted and auth.uid() in (b.owner_id, b.partner_id)) then
    return 0;
  end if;
  insert into public.shared_slots (binder_id, card_id, player_id, found_at)
    select binder, c->>'id', auth.uid(), coalesce((c->>'at')::timestamptz, now())
    from jsonb_array_elements(cards) c
    where coalesce(c->>'id', '') <> ''
  on conflict (binder_id, card_id) do update
    set player_id = excluded.player_id, found_at = excluded.found_at
    where excluded.found_at < public.shared_slots.found_at;
  get diagnostics n = row_count;
  return n;
end $f$;
grant execute on function public.add_shared_cards(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';
"""


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method, headers={
        "Authorization": "Bearer " + TOKEN, "Content-Type": "application/json",
        "User-Agent": "SlabRoller-setup/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        text = r.read().decode() or "null"
        return json.loads(text)


def main(out_file):
    if not TOKEN:
        print("No SUPABASE_ACCESS_TOKEN secret yet: online features stay off.")
        return
    projects = call("GET", "/projects")
    if not projects:
        print("The Supabase account has no project yet.")
        return
    ref = projects[0]["id"]
    print("Using project", projects[0].get("name"), ref)
    keys = call("GET", f"/projects/{ref}/api-keys")
    anon = next((k["api_key"] for k in keys if k.get("name") == "anon"), None) \
        or next((k["api_key"] for k in keys if k.get("type") == "publishable"), None)
    if not anon:
        print("Couldn't find the public key.")
        return
    try:
        call("PATCH", f"/projects/{ref}/config/auth", {"external_anonymous_users_enabled": True})
        print("Sign-in without email: on")
    except Exception as e:
        print("Couldn't switch on sign-in without email:", e)
    call("POST", f"/projects/{ref}/database/query", {"query": SCHEMA})
    print("Tables ready")
    with open(out_file, "w", encoding="utf-8") as f:
        f.write("// Written by the GitHub build (tools/setup_online.py).\n")
        f.write("enum OnlineConfig {\n")
        f.write(f'    static let url = "https://{ref}.supabase.co"\n')
        f.write(f'    static let key = "{anon}"\n')
        f.write("}\n")
    print("Online features: on")


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except Exception as e:
        print("Online setup failed, building without it:", e)
