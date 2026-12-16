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
4. Project Settings → API: copy the **Project URL** and the **anon public** key.
   Never use the `service_role` key in the app.
5. Codemagic → Teams/App → Environment variables, group `retrotv_signing`:
   - `SUPABASE_URL` = project URL (https://…supabase.co)
   - `SUPABASE_ANON_KEY` = anon key
6. Rebuild. The values are written into Info.plist at build time and are not
   in source control. The anon key is designed to be public; RLS protects data.

## Data kept on the server

Display name, connections, invitations, blocks, notes, gifts, sticker
ownership, and (only when "Share my listening" is on) the current track.
Photos, videos, Home Screen screenshots, wallpaper crops, custom stickers and
Spotify tokens never leave the device. `delete_account()` deletes the auth
user; foreign keys cascade to every row the user owns.
