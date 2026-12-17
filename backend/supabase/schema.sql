-- Something Stupid · Test One backend schema for Supabase (Postgres 15+).
--
-- Run once in Supabase → SQL Editor. Safe to re-run: it drops and recreates
-- the functions, but keeps tables and data (tables use IF NOT EXISTS).
--
-- Security model
--   • Every table has Row Level Security enabled.
--   • Clients may only SELECT their own rows (or friends' listening status).
--   • Every write goes through a SECURITY DEFINER function below, which checks
--     auth.uid(), connections and blocks, so the rules live in one place.
--   • Execute rights are granted to the `authenticated` role only.

-- ───────────────────────────── Tables ─────────────────────────────

create table if not exists public.profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 30),
  created_at   timestamptz not null default now()
);

create table if not exists public.connections (
  user_a     uuid not null references public.profiles(id) on delete cascade,
  user_b     uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_a, user_b),
  check (user_a < user_b)
);

create table if not exists public.blocks (
  blocker    uuid not null references public.profiles(id) on delete cascade,
  blocked    uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);

create table if not exists public.invitations (
  id           uuid primary key default gen_random_uuid(),
  code         text not null unique check (code ~ '^[A-HJ-NP-Z2-9]{8}$'),
  inviter      uuid not null references public.profiles(id) on delete cascade,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null default now() + interval '7 days',
  status       text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'expired')),
  responded_by uuid references public.profiles(id) on delete set null
);

create table if not exists public.listening_status (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  track       jsonb,
  is_playing  boolean not null default false,
  progress_ms integer not null default 0 check (progress_ms >= 0),
  captured_at timestamptz not null default now(),
  source      text not null default 'spotify' check (source in ('spotify', 'simulated'))
);

create table if not exists public.notes (
  id                   uuid primary key default gen_random_uuid(),
  sender               uuid not null references public.profiles(id) on delete cascade,
  recipient            uuid not null references public.profiles(id) on delete cascade,
  body                 text not null check (char_length(body) between 1 and 600),
  paper                text not null default 'plain' check (paper in ('plain', 'lined', 'grid')),
  created_at           timestamptz not null default now(),
  read_at              timestamptz,
  saved_at             timestamptz,
  hidden_for_sender    boolean not null default false,
  hidden_for_recipient boolean not null default false
);
create index if not exists notes_recipient_idx on public.notes (recipient, created_at desc);
create index if not exists notes_sender_idx on public.notes (sender, created_at desc);

create table if not exists public.sticker_catalog (
  id         text primary key,
  name       text not null,
  asset_name text not null,
  is_premium boolean not null default false,
  active     boolean not null default true
);

insert into public.sticker_catalog (id, name, asset_name, is_premium) values
  ('heart', 'Heart', 'sticker_heart', false),
  ('star', 'Star', 'sticker_star', false),
  ('spark', 'Spark', 'sticker_spark', false),
  ('moon', 'Moon', 'sticker_moon', false),
  ('flower', 'Flower', 'sticker_flower', false),
  ('record', 'Record', 'sticker_record', false),
  ('bow', 'Bow', 'sticker_bow', false),
  ('lightning', 'Lightning', 'sticker_lightning', false),
  ('smile', 'Smile', 'sticker_smile', false),
  ('fish', 'Fish', 'sticker_fish', false),
  ('cherries', 'Cherries', 'sticker_cherries', false),
  ('butterfly', 'Butterfly', 'sticker_butterfly', false),
  ('cassette', 'Cassette', 'sticker_cassette', false),
  ('sun', 'Sun', 'sticker_sun', false),
  ('wave', 'Wave', 'sticker_wave', false),
  ('burst', 'Burst', 'sticker_burst', false),
  ('cat_star', 'Kitty star', 'sticker_cat_star', false),
  ('star_boots', 'Star in boots', 'sticker_star_boots', false)
on conflict (id) do nothing;

create table if not exists public.gifts (
  id         uuid primary key default gen_random_uuid(),
  sender     uuid not null references public.profiles(id) on delete cascade,
  recipient  uuid not null references public.profiles(id) on delete cascade,
  sticker_id text not null references public.sticker_catalog(id),
  message    text not null default '' check (char_length(message) <= 140),
  wrapping   text not null default 'box' check (wrapping in ('box', 'envelope', 'none')),
  client_key text not null check (char_length(client_key) between 8 and 64),
  created_at timestamptz not null default now(),
  opened_at  timestamptz,
  unique (sender, client_key)            -- a retried send never creates a second gift
);
create index if not exists gifts_recipient_idx on public.gifts (recipient, created_at desc);

-- Ownership only. Where a sticker sits on the TV is stored on the device.
create table if not exists public.inventory_items (
  id            uuid primary key default gen_random_uuid(),
  owner         uuid not null references public.profiles(id) on delete cascade,
  sticker_id    text not null references public.sticker_catalog(id),
  source        text not null check (source in ('starter', 'gift')),
  gift_id       uuid unique references public.gifts(id) on delete set null,  -- opening twice is impossible
  received_from uuid references public.profiles(id) on delete set null,
  acquired_at   timestamptz not null default now()
);
create unique index if not exists inventory_one_starter on public.inventory_items (owner, sticker_id) where source = 'starter';

-- Mixtapes: a title, dedication, case design and Spotify song list sent to a
-- friend. Songs play in Spotify only; nothing here streams audio.
create table if not exists public.mixtapes (
  id         uuid primary key default gen_random_uuid(),
  sender     uuid not null references public.profiles(id) on delete cascade,
  recipient  uuid not null references public.profiles(id) on delete cascade,
  title      text not null check (char_length(title) between 1 and 40),
  dedication text not null default '' check (char_length(dedication) <= 300),
  design     jsonb not null default '{}'::jsonb check (jsonb_typeof(design) = 'object'),
  tracks     jsonb not null,               -- 0…30 songs (Memory CDs may have none); see check below
  client_key text not null check (char_length(client_key) between 8 and 64),
  created_at timestamptz not null default now(),
  opened_at  timestamptz,
  unique (sender, client_key)            -- a retried send never creates a second mixtape
);
-- Burned CDs: a Memory CD can hold no songs. Replaces the original 1…30 check.
alter table public.mixtapes drop constraint if exists mixtapes_tracks_check;
alter table public.mixtapes add constraint mixtapes_tracks_check
  check (case when jsonb_typeof(tracks) = 'array' then jsonb_array_length(tracks) between 0 and 30 else false end);
create index if not exists mixtapes_recipient_idx on public.mixtapes (recipient, created_at desc);
create index if not exists mixtapes_sender_idx on public.mixtapes (sender, created_at desc);

-- ───────────────────────────── RLS ─────────────────────────────

alter table public.profiles         enable row level security;
alter table public.connections      enable row level security;
alter table public.blocks           enable row level security;
alter table public.invitations      enable row level security;
alter table public.listening_status enable row level security;
alter table public.notes            enable row level security;
alter table public.sticker_catalog  enable row level security;
alter table public.gifts            enable row level security;
alter table public.inventory_items  enable row level security;
alter table public.mixtapes         enable row level security;

create or replace function public.is_connected(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.connections where user_a = least(a, b) and user_b = greatest(a, b));
$$;

create or replace function public.is_blocked(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.blocks where (blocker = a and blocked = b) or (blocker = b and blocked = a));
$$;

drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_connected(id, auth.uid()));

drop policy if exists connections_read on public.connections;
create policy connections_read on public.connections for select to authenticated
  using (auth.uid() in (user_a, user_b));

drop policy if exists blocks_read on public.blocks;
create policy blocks_read on public.blocks for select to authenticated
  using (blocker = auth.uid());

drop policy if exists invitations_read on public.invitations;
create policy invitations_read on public.invitations for select to authenticated
  using (inviter = auth.uid());

drop policy if exists listening_read on public.listening_status;
create policy listening_read on public.listening_status for select to authenticated
  using (user_id = auth.uid() or (public.is_connected(user_id, auth.uid()) and not public.is_blocked(user_id, auth.uid())));

drop policy if exists notes_read on public.notes;
create policy notes_read on public.notes for select to authenticated
  using ((sender = auth.uid() and not hidden_for_sender) or (recipient = auth.uid() and not hidden_for_recipient));

drop policy if exists catalog_read on public.sticker_catalog;
create policy catalog_read on public.sticker_catalog for select to authenticated using (active);

drop policy if exists gifts_read on public.gifts;
create policy gifts_read on public.gifts for select to authenticated
  using (sender = auth.uid() or recipient = auth.uid());

drop policy if exists mixtapes_read on public.mixtapes;
create policy mixtapes_read on public.mixtapes for select to authenticated
  using (sender = auth.uid() or recipient = auth.uid());

drop policy if exists inventory_read on public.inventory_items;
create policy inventory_read on public.inventory_items for select to authenticated
  using (owner = auth.uid());

-- No INSERT / UPDATE / DELETE policies: all writes go through the functions below.

-- ───────────────────────────── Helpers ─────────────────────────────

create or replace function public._me() returns uuid
language plpgsql stable as $$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  return auth.uid();
end;
$$;

-- ───────────────────────────── Account ─────────────────────────────

drop function if exists public.save_profile(text);
create function public.save_profile(p_display_name text)
returns table (id uuid, display_name text)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_name text := btrim(p_display_name);
begin
  if char_length(v_name) not between 1 and 30 then
    raise exception 'invalid_name';
  end if;
  insert into public.profiles as p (id, display_name) values (v_me, v_name)
    on conflict on constraint profiles_pkey do update set display_name = excluded.display_name;
  -- Starter pack: one of every free sticker, granted once.
  insert into public.inventory_items (owner, sticker_id, source)
    select v_me, c.id, 'starter' from public.sticker_catalog c where c.active and not c.is_premium
    on conflict do nothing;
  return query select p.id, p.display_name from public.profiles p where p.id = v_me;
end;
$$;

drop function if exists public.delete_account();
create function public.delete_account() returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  v_me uuid := public._me();
begin
  -- Cascades remove the profile, connections, notes, gifts, mixtapes and inventory.
  delete from auth.users where id = v_me;
end;
$$;

-- ───────────────────────────── Invitations ─────────────────────────────

drop function if exists public.create_invitation();
create function public.create_invitation()
returns table (id uuid, code text, inviter_id uuid, inviter_name text, created_at timestamptz, expires_at timestamptz, status text)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_code text;
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_id uuid;
  v_bytes bytea;
  i int;
begin
  if not exists (select 1 from public.profiles p where p.id = v_me) then
    raise exception 'not_signed_in';
  end if;
  loop
    -- gen_random_uuid() uses the strong random source; skip the fixed version/variant bytes.
    v_bytes := uuid_send(gen_random_uuid());
    v_code := '';
    for i in 1..8 loop
      v_code := v_code || substr(v_alphabet, 1 + (get_byte(v_bytes, case when i <= 6 then i - 1 else i + 3 end) % 32), 1);
    end loop;
    begin
      insert into public.invitations (code, inviter) values (v_code, v_me) returning invitations.id into v_id;
      exit;
    exception when unique_violation then
      -- try another code
    end;
  end loop;
  return query
    select i2.id, i2.code, i2.inviter, p.display_name, i2.created_at, i2.expires_at, i2.status
    from public.invitations i2 join public.profiles p on p.id = i2.inviter where i2.id = v_id;
end;
$$;

drop function if exists public.get_invitation(text);
create function public.get_invitation(p_code text)
returns table (id uuid, code text, inviter_id uuid, inviter_name text, created_at timestamptz, expires_at timestamptz, status text)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  return query
    select i.id, i.code, i.inviter, p.display_name, i.created_at, i.expires_at,
           case when i.status = 'pending' and i.expires_at < now() then 'expired' else i.status end
    from public.invitations i join public.profiles p on p.id = i.inviter
    where i.code = upper(p_code)
      and not public.is_blocked(i.inviter, v_me);
end;
$$;

drop function if exists public.accept_invitation(text);
create function public.accept_invitation(p_code text)
returns table (friend_id uuid, display_name text, since timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_inv public.invitations%rowtype;
begin
  if not exists (select 1 from public.profiles p where p.id = v_me) then
    raise exception 'not_signed_in';
  end if;
  select * into v_inv from public.invitations where code = upper(p_code) for update;
  if not found then raise exception 'invitation_not_found'; end if;
  if v_inv.inviter = v_me then raise exception 'own_invitation'; end if;
  if v_inv.status <> 'pending' or v_inv.expires_at < now() then raise exception 'invitation_expired'; end if;
  if public.is_blocked(v_inv.inviter, v_me) then raise exception 'blocked'; end if;
  if public.is_connected(v_inv.inviter, v_me) then raise exception 'already_connected'; end if;

  insert into public.connections (user_a, user_b)
    values (least(v_inv.inviter, v_me), greatest(v_inv.inviter, v_me));
  update public.invitations set status = 'accepted', responded_by = v_me where invitations.id = v_inv.id;

  return query
    select p.id, p.display_name, c.created_at
    from public.profiles p
    join public.connections c on c.user_a = least(v_inv.inviter, v_me) and c.user_b = greatest(v_inv.inviter, v_me)
    where p.id = v_inv.inviter;
end;
$$;

drop function if exists public.decline_invitation(text);
create function public.decline_invitation(p_code text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  update public.invitations set status = 'declined', responded_by = v_me
    where code = upper(p_code) and status = 'pending' and inviter <> v_me;
end;
$$;

-- ───────────────────────────── Connections & blocks ─────────────────────────────

drop function if exists public.my_connections();
create function public.my_connections()
returns table (friend_id uuid, display_name text, since timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  return query
    select p.id, p.display_name, c.created_at
    from public.connections c
    join public.profiles p on p.id = case when c.user_a = v_me then c.user_b else c.user_a end
    where v_me in (c.user_a, c.user_b)
    order by c.created_at;
end;
$$;

drop function if exists public.remove_connection(uuid);
create function public.remove_connection(p_friend uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  delete from public.connections where user_a = least(v_me, p_friend) and user_b = greatest(v_me, p_friend);
end;
$$;

drop function if exists public.block_user(uuid);
create function public.block_user(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  if p_user = v_me then raise exception 'blocked'; end if;
  insert into public.blocks (blocker, blocked) values (v_me, p_user) on conflict do nothing;
  delete from public.connections where user_a = least(v_me, p_user) and user_b = greatest(v_me, p_user);
  update public.notes set hidden_for_recipient = true where sender = p_user and recipient = v_me;
  delete from public.mixtapes where sender = p_user and recipient = v_me and opened_at is null;
  update public.invitations set status = 'expired' where inviter in (v_me, p_user) and status = 'pending'
    and (responded_by is null);
end;
$$;

drop function if exists public.unblock_user(uuid);
create function public.unblock_user(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  delete from public.blocks where blocker = v_me and blocked = p_user;
end;
$$;

drop function if exists public.my_blocked();
create function public.my_blocked()
returns table (id uuid, display_name text)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  return query
    select p.id, p.display_name from public.blocks b join public.profiles p on p.id = b.blocked where b.blocker = v_me;
end;
$$;

-- ───────────────────────────── Listening ─────────────────────────────

drop function if exists public.publish_listening(jsonb, boolean, integer, text);
create function public.publish_listening(p_track jsonb, p_is_playing boolean, p_progress_ms integer, p_source text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  if p_source not in ('spotify', 'simulated') then raise exception 'invalid_source'; end if;
  if p_track is not null and pg_column_size(p_track) > 4000 then raise exception 'invalid_track'; end if;
  insert into public.listening_status (user_id, track, is_playing, progress_ms, captured_at, source)
    values (v_me, p_track, coalesce(p_is_playing, false), greatest(coalesce(p_progress_ms, 0), 0), now(), p_source)
  on conflict (user_id) do update set
    track = excluded.track, is_playing = excluded.is_playing, progress_ms = excluded.progress_ms,
    captured_at = excluded.captured_at, source = excluded.source;
end;
$$;

drop function if exists public.clear_listening();
create function public.clear_listening() returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.listening_status where user_id = public._me();
end;
$$;

drop function if exists public.friends_listening();
create function public.friends_listening()
returns table (user_id uuid, track jsonb, is_playing boolean, progress_ms integer, captured_at timestamptz, source text)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  return query
    select l.user_id, l.track, l.is_playing, l.progress_ms, l.captured_at, l.source
    from public.listening_status l
    where public.is_connected(l.user_id, v_me) and not public.is_blocked(l.user_id, v_me);
end;
$$;

-- ───────────────────────────── Notes ─────────────────────────────

drop function if exists public._note_rows(uuid);
create function public._note_rows(p_viewer uuid)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, body text,
               paper text, created_at timestamptz, read_at timestamptz, saved_at timestamptz)
language sql stable security definer set search_path = public as $$
  select n.id, n.sender, s.display_name, n.recipient, r.display_name, n.body, n.paper, n.created_at, n.read_at, n.saved_at
  from public.notes n
  join public.profiles s on s.id = n.sender
  join public.profiles r on r.id = n.recipient
  where (n.sender = p_viewer and not n.hidden_for_sender)
     or (n.recipient = p_viewer and not n.hidden_for_recipient)
  order by n.created_at desc
  limit 200;
$$;
revoke all on function public._note_rows(uuid) from public, anon, authenticated;

drop function if exists public.send_note(uuid, text, text);
create function public.send_note(p_recipient uuid, p_body text, p_paper text)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, body text,
               paper text, created_at timestamptz, read_at timestamptz, saved_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_body text := btrim(p_body);
  v_id uuid;
begin
  if char_length(v_body) = 0 then raise exception 'empty_note'; end if;
  if char_length(v_body) > 600 then raise exception 'note_too_long'; end if;
  if not public.is_connected(v_me, p_recipient) then raise exception 'not_connected'; end if;
  if public.is_blocked(v_me, p_recipient) then raise exception 'blocked'; end if;
  insert into public.notes (sender, recipient, body, paper) values (v_me, p_recipient, v_body, p_paper)
    returning notes.id into v_id;
  return query select r.* from public._note_rows(v_me) r where r.id = v_id;
end;
$$;

drop function if exists public.my_notes();
create function public.my_notes()
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, body text,
               paper text, created_at timestamptz, read_at timestamptz, saved_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  return query select * from public._note_rows(public._me());
end;
$$;

drop function if exists public.mark_note_read(uuid);
create function public.mark_note_read(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.notes set read_at = coalesce(read_at, now()) where id = p_id and recipient = public._me();
end;
$$;

drop function if exists public.set_note_saved(uuid, boolean);
create function public.set_note_saved(p_id uuid, p_saved boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.notes set saved_at = case when p_saved then coalesce(saved_at, now()) else null end
    where id = p_id and recipient = public._me();
end;
$$;

drop function if exists public.delete_note(uuid);
create function public.delete_note(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  update public.notes set hidden_for_recipient = true where id = p_id and recipient = v_me;
  update public.notes set hidden_for_sender = true where id = p_id and sender = v_me;
  delete from public.notes where id = p_id and hidden_for_sender and hidden_for_recipient;
end;
$$;

-- ───────────────────────────── Stickers & gifts ─────────────────────────────

drop function if exists public.my_inventory();
create function public.my_inventory()
returns table (id uuid, sticker_id text, source text, received_from_id uuid, received_from_name text, acquired_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  return query
    select i.id, i.sticker_id, i.source, i.received_from, p.display_name, i.acquired_at
    from public.inventory_items i left join public.profiles p on p.id = i.received_from
    where i.owner = v_me
    order by i.acquired_at;
end;
$$;

drop function if exists public._gift_rows(uuid);
create function public._gift_rows(p_viewer uuid)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, sticker_id text,
               message text, wrapping text, created_at timestamptz, opened_at timestamptz)
language sql stable security definer set search_path = public as $$
  select g.id, g.sender, s.display_name, g.recipient, r.display_name, g.sticker_id, g.message, g.wrapping, g.created_at, g.opened_at
  from public.gifts g
  join public.profiles s on s.id = g.sender
  join public.profiles r on r.id = g.recipient
  where g.sender = p_viewer or g.recipient = p_viewer
  order by g.created_at desc
  limit 200;
$$;
revoke all on function public._gift_rows(uuid) from public, anon, authenticated;

drop function if exists public.send_gift(uuid, text, text, text, text);
create function public.send_gift(p_recipient uuid, p_sticker text, p_message text, p_wrapping text, p_client_key text)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, sticker_id text,
               message text, wrapping text, created_at timestamptz, opened_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_id uuid;
begin
  -- Retried request: return the gift that was already created.
  select g.id into v_id from public.gifts g where g.sender = v_me and g.client_key = p_client_key;
  if v_id is null then
    if not public.is_connected(v_me, p_recipient) then raise exception 'not_connected'; end if;
    if public.is_blocked(v_me, p_recipient) then raise exception 'blocked'; end if;
    -- Test One: only free catalogue stickers the sender owns can be given.
    if not exists (select 1 from public.sticker_catalog c where c.id = p_sticker and c.active and not c.is_premium)
       or not exists (select 1 from public.inventory_items i where i.owner = v_me and i.sticker_id = p_sticker) then
      raise exception 'sticker_unavailable';
    end if;
    insert into public.gifts (sender, recipient, sticker_id, message, wrapping, client_key)
      values (v_me, p_recipient, p_sticker, left(btrim(coalesce(p_message, '')), 140), p_wrapping, p_client_key)
      on conflict (sender, client_key) do nothing
      returning gifts.id into v_id;
    if v_id is null then
      select g.id into v_id from public.gifts g where g.sender = v_me and g.client_key = p_client_key;
    end if;
  end if;
  return query select r.* from public._gift_rows(v_me) r where r.id = v_id;
end;
$$;

drop function if exists public.my_gifts();
create function public.my_gifts()
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, sticker_id text,
               message text, wrapping text, created_at timestamptz, opened_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  return query select * from public._gift_rows(public._me());
end;
$$;

drop function if exists public.open_gift(uuid);
create function public.open_gift(p_id uuid)
returns table (id uuid, sticker_id text, source text, received_from_id uuid, received_from_name text, acquired_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_gift public.gifts%rowtype;
begin
  select * into v_gift from public.gifts g where g.id = p_id and g.recipient = v_me for update;
  if not found then raise exception 'not_found'; end if;
  update public.gifts set opened_at = coalesce(opened_at, now()) where gifts.id = p_id;
  -- gift_id is unique, so a second open returns the same item.
  insert into public.inventory_items (owner, sticker_id, source, gift_id, received_from)
    values (v_me, v_gift.sticker_id, 'gift', v_gift.id, v_gift.sender)
    on conflict (gift_id) do nothing;
  return query
    select i.id, i.sticker_id, i.source, i.received_from, p.display_name, i.acquired_at
    from public.inventory_items i left join public.profiles p on p.id = i.received_from
    where i.gift_id = v_gift.id;
end;
$$;

-- ───────────────────────────── Mixtapes ─────────────────────────────

drop function if exists public._mixtape_rows(uuid);
create function public._mixtape_rows(p_viewer uuid)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, title text,
               dedication text, design jsonb, tracks jsonb, created_at timestamptz, opened_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.sender, s.display_name, m.recipient, r.display_name, m.title, m.dedication, m.design, m.tracks,
         m.created_at, m.opened_at
  from public.mixtapes m
  join public.profiles s on s.id = m.sender
  join public.profiles r on r.id = m.recipient
  where m.sender = p_viewer or m.recipient = p_viewer
  order by m.created_at desc
  limit 100;
$$;
revoke all on function public._mixtape_rows(uuid) from public, anon, authenticated;

drop function if exists public.send_mixtape(uuid, text, text, jsonb, jsonb, text);
create function public.send_mixtape(p_recipient uuid, p_title text, p_dedication text, p_design jsonb, p_tracks jsonb, p_client_key text)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, title text,
               dedication text, design jsonb, tracks jsonb, created_at timestamptz, opened_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
  v_id uuid;
begin
  select m.id into v_id from public.mixtapes m where m.sender = v_me and m.client_key = p_client_key;
  if v_id is null then
    if not public.is_connected(v_me, p_recipient) then raise exception 'not_connected'; end if;
    if public.is_blocked(v_me, p_recipient) then raise exception 'blocked'; end if;
    if p_design is null or jsonb_typeof(p_design) <> 'object' or pg_column_size(p_design) > 12000
       or p_tracks is null or jsonb_typeof(p_tracks) <> 'array' or pg_column_size(p_tracks) > 30000
       or char_length(btrim(coalesce(p_title, ''))) not between 1 and 40
       or char_length(btrim(coalesce(p_dedication, ''))) > 300 then
      raise exception 'invalid_mixtape';
    end if;
    if jsonb_array_length(p_tracks) not between 0 and 30 then raise exception 'invalid_mixtape'; end if;
    -- Only burned CDs (design.cdKind set) may be sent without songs.
    if jsonb_array_length(p_tracks) = 0 and coalesce(p_design->>'cdKind', '') = '' then raise exception 'invalid_mixtape'; end if;
    insert into public.mixtapes (sender, recipient, title, dedication, design, tracks, client_key)
      values (v_me, p_recipient, btrim(p_title), btrim(coalesce(p_dedication, '')), p_design, p_tracks, p_client_key)
      on conflict (sender, client_key) do nothing
      returning mixtapes.id into v_id;
    if v_id is null then
      select m.id into v_id from public.mixtapes m where m.sender = v_me and m.client_key = p_client_key;
    end if;
  end if;
  return query select r.* from public._mixtape_rows(v_me) r where r.id = v_id;
end;
$$;

drop function if exists public.my_mixtapes();
create function public.my_mixtapes()
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, title text,
               dedication text, design jsonb, tracks jsonb, created_at timestamptz, opened_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  return query select * from public._mixtape_rows(public._me());
end;
$$;

drop function if exists public.open_mixtape(uuid);
create function public.open_mixtape(p_id uuid)
returns table (id uuid, sender_id uuid, sender_name text, recipient_id uuid, recipient_name text, title text,
               dedication text, design jsonb, tracks jsonb, created_at timestamptz, opened_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public._me();
begin
  update public.mixtapes m set opened_at = coalesce(m.opened_at, now()) where m.id = p_id and m.recipient = v_me;
  if not found then raise exception 'not_found'; end if;
  return query select r.* from public._mixtape_rows(v_me) r where r.id = p_id;
end;
$$;

-- ───────────────────────────── Grants ─────────────────────────────

revoke all on all functions in schema public from public, anon;
grant execute on function
  public.save_profile(text), public.delete_account(),
  public.create_invitation(), public.get_invitation(text), public.accept_invitation(text), public.decline_invitation(text),
  public.my_connections(), public.remove_connection(uuid), public.block_user(uuid), public.unblock_user(uuid), public.my_blocked(),
  public.publish_listening(jsonb, boolean, integer, text), public.clear_listening(), public.friends_listening(),
  public.send_note(uuid, text, text), public.my_notes(), public.mark_note_read(uuid), public.set_note_saved(uuid, boolean), public.delete_note(uuid),
  public.my_inventory(), public.send_gift(uuid, text, text, text, text), public.my_gifts(), public.open_gift(uuid),
  public.send_mixtape(uuid, text, text, jsonb, jsonb, text), public.my_mixtapes(), public.open_mixtape(uuid)
to authenticated;
-- Used inside RLS policies, so authenticated must be able to call them.
grant execute on function public.is_connected(uuid, uuid), public.is_blocked(uuid, uuid), public._me() to authenticated;
-- Tables: read-only for signed-in users (RLS above limits rows to their
-- own); every write goes through the SECURITY DEFINER functions. Nothing
-- for anon. Made explicit so it doesn't depend on project defaults.
revoke all on all tables in schema public from anon;
revoke insert, update, delete, truncate, references, trigger on all tables in schema public from authenticated;
grant select on all tables in schema public to authenticated;


-- ─────────────────────────────────────────────────────────────────────────
-- Drop photos (Storage). Private bucket; JPEGs up to 2 MB.
-- Path: <sender uid>/<uuid>.jpg. The sender can upload into their own
-- folder only. A photo can be read by its sender, and by the recipient of
-- a Drop from that sender whose design lists the path in "photoPaths".
-- Safe to re-run.
-- ─────────────────────────────────────────────────────────────────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('drop-photos', 'drop-photos', false, 2097152, array['image/jpeg'])
on conflict (id) do update
  set public = false, file_size_limit = 2097152, allowed_mime_types = array['image/jpeg'];

-- True when the signed-in user received a Drop that lists this photo.
-- SECURITY DEFINER so the check doesn't depend on table grants.
create or replace function public.can_read_drop_photo(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.mixtapes m
    where m.recipient = auth.uid()
      and m.sender::text = split_part(p_name, '/', 1)
      and (m.design -> 'photoPaths') ? p_name
  );
$$;
revoke all on function public.can_read_drop_photo(text) from public, anon;
grant execute on function public.can_read_drop_photo(text) to authenticated;

drop policy if exists "drop photos: upload own" on storage.objects;
create policy "drop photos: upload own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'drop-photos' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "drop photos: read sender or recipient" on storage.objects;
create policy "drop photos: read sender or recipient" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'drop-photos' and (
      (storage.foldername(name))[1] = auth.uid()::text
      or public.can_read_drop_photo(name)
    )
  );

drop policy if exists "drop photos: delete own" on storage.objects;
create policy "drop photos: delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'drop-photos' and (storage.foldername(name))[1] = auth.uid()::text);
