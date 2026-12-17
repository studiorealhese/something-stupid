# Backend (Supabase)

The app talks to Supabase over plain HTTPS (no SDK): GoTrue for anonymous
accounts and PostgREST RPC for everything else. Every table has Row Level
Security with **read-only** policies; all writes go through `SECURITY DEFINER`
functions in `backend/supabase/schema.sql`, which check connections, blocks
and ownership. Gifts are idempotent (`unique(sender, client_key)`), opening a
gift is idempotent (`inventory_items.gift_id unique`).

Without configuration the app runs an on-device **demo backend** (simulated
friends Jules and Alex, labelled "demo" everywhere).

## Cost

Supabase Free tier is enough for Test One (500 MB database, 50k monthly
active users). Free projects pause after a week of inactivity. Pro is
$25/month if that becomes a problem. Nothing is paid until you choose it.

## Setup (done by the account owner)

1. Create a project at supabase.com (choose a region near your testers).
2. Authentication → Sign In / Providers → enable **Allow anonymous sign-ins**.
3. SQL Editor → paste and run `backend/supabase/schema.sql`.
4. Project Settings → API Keys: copy the **Project URL** and either the new
   **publishable** key (`sb_publishable_…`) or the legacy **anon** key (a JWT).
   Never use a `sb_secret_…` or `service_role` key: the app ignores them and
   the TestFlight build refuses them.
5. Codemagic → Teams/App → Environment variables, group `retrotv_signing`:
   - `SUPABASE_URL` = project URL (https://…supabase.co)
   - `SUPABASE_PUBLISHABLE_KEY` = publishable key, **or** `SUPABASE_ANON_KEY` = legacy anon key
     (the publishable key wins when both are set). Either way the key only goes
     in the `apikey` header; the signed-in user's own token goes in `Authorization`.
6. Rebuild. The values are written into Info.plist at build time and are not
   in source control. The anon key is designed to be public; RLS protects data.

## Data kept on the server

Display name, connections, invitations, blocks, notes, gifts, mixtapes
(title, dedication, case design and the Spotify song list), sticker
ownership, and (only when "Share my listening" is on) the current track.
Drop photos are uploaded to the private `drop-photos` bucket (resized to at
most 1600 px, about 600 KB, with location and camera metadata removed);
only the sender and the recipient can read them, and deleting the account
deletes them. Other photos, videos, Home Screen screenshots, wallpaper crops, custom stickers and
Spotify tokens never leave the device. `delete_account()` deletes the auth
user; foreign keys cascade to every row the user owns.

Same Frequency adds no server data: each iPhone compares its own playback
with the listening status friends already share. Mixtapes need the
`mixtapes` table and the `send_mixtape`, `my_mixtapes` and
`open_mixtape` functions from `schema.sql` (re-run it; it is safe to run
again). Until then the app keeps working and only mixtapes are missing.
