# IMS Field (IMS-app)

The phone app for pilots, surveyors and administrators in the field, plus the Supabase
(PostgreSQL) database it uses. It is built with Expo (React Native, TypeScript), Android
first.

**What you can do on the phone**

- Sign in.
- See your projects (assigned and completed; administrators see all).
- Check equipment out to a project, with the full readiness check live as you tick items.
- Return equipment: the condition of each item, and GCP banners brought back.
- Log flights and survey sessions.
- Scan an equipment QR label to see the item: whether it may be used, where it is, its
  usage, papers, maintenance and defects.
- Report a defect.
- Record a battery check.

Planning work stays on the desktop app: projects, people, approvals, maintenance sign-off
and reports.

## How it fits together

```
 Phone (IMS-app) ──HTTPS──► Supabase ──► PostgreSQL
                             │  Auth: sign-in, sessions
                             │  API: ONLY the functions in public (supabase/migrations/*_api.sql)
                             ▼
                  private schema "ims": every table, never exposed
```

- **All data lives in the private `ims` schema.** The Supabase API never exposes it, row
  level security is on for every table with no policies, and no client role is granted
  anything. A signed-in phone cannot read or write a single table directly. Tests check
  this.
- **Everything goes through 13 database functions.** Each one checks who is calling and what
  their role allows, validates every input, locks the rows it changes and runs in one
  transaction. It also carries a request id, so a retried request never does the work twice.
- **The rules are the desktop app's rules**, written as PostgreSQL functions
  (`*_rules.sql`): readiness checks, grounding, maintenance due, battery limits, documents,
  bookings, licences and GCP stock. The messages use the same words as the desktop. The
  tests cover each rule.
- **Reference data comes from the desktop app.** Equipment kinds, kit templates, the
  maintenance programme and battery limits are generated from the desktop app's
  definitions (`supabase/generate_reference_data.py`), with the same ids. A desktop test
  fails if they drift apart.

## Security

| Area | What is done |
|---|---|
| Data access | Private schema, RLS on every table, no grants to `anon`/`authenticated`; only the API functions are callable, and only when signed in |
| Functions | `security definer` with an empty `search_path`; every caller is checked against the IMS user table (deactivated or unlinked accounts are refused) |
| Integrity | One transaction per action; rows are locked in a fixed order (two phones can never take the same drone); idempotent request ids; audit log of every change |
| Input | Every argument validated on the server (lengths, ranges, list sizes, types); QR codes are accepted only if they are IMS labels, and links are never opened |
| Accounts | Supabase Auth, no public sign-up (`config.toml`), 12+ character passwords with mixed characters, rate limits, refresh-token rotation; changing the password needs the current one |
| Session on the phone | Kept in the Android Keystore / iOS Keychain (`expo-secure-store`), never in plain files; excluded from backups; the app locks after 5 minutes in the background and asks for the phone's fingerprint, face or PIN |
| App | Only the public anon key is in the app (it refuses to start with a secret key or a non-HTTPS address); Android backup is off; only the camera permission is used, and microphone, storage and location are blocked; no logging of data; errors are shown as plain sentences without internal details |
| Supply chain | Locked dependencies (`package-lock.json`); CI fails on high or critical vulnerabilities in what ships |

Known and accepted: `npm audit` reports a moderate issue in `minimatch`. It is used by
Expo's build tools and Jest on the developer's machine, and it is not part of the app.

## Setting up Supabase (once)

1. **Create a Supabase project** in the Mumbai region, with a strong database password.
2. **Run the migrations** in `supabase/migrations`, in order. Either use
   `supabase link --project-ref <ref>` then `supabase db push` (Supabase CLI), or paste
   each file into the SQL editor in name order.
3. **Apply the auth settings**: `supabase config push`, or set them by hand.
   - Authentication: turn off "Allow new users to sign up", set the minimum password
     length to 12 with lower, upper, digits and symbols, and turn on "Secure password change".
   - Turn on leaked-password protection.
4. **Invite each person** (Authentication > Users > Invite) with the same email as in IMS.
5. **Load the IMS people and data.** Until the desktop app connects to Supabase (its next
   sprint), add people to `ims.users` in the SQL editor. Then link the sign-in accounts:
   ```sql
   select * from ims.link_accounts();   -- links everyone whose email matches
   ```
   `ims.unlink_account('email')` stops someone's access at once.

Never put the **service_role / secret key** in the app, in `.env` files or in chat. The
app needs only the project URL and the **anon / publishable** key.

## Running the app

```bash
npm install
cp .env.example .env.local     # then fill in the URL and anon key
npx expo run:android           # a development build on a phone or emulator
```

Release builds come from Expo's build service: `npx eas-cli@latest build -p android`.
Set the two `EXPO_PUBLIC_*` values as build environment variables.

## Checks

```bash
npx tsc --noEmit && npx expo lint && npx jest     # the app
npx expo export --platform android                # the Android bundle builds
```

```bash
cd supabase/tests                                 # the database (real PostgreSQL)
uv run --no-project --python 3.12 --with pgserver --with "psycopg[binary]" --with pytest python -m pytest -c pytest.ini
```

CI runs all of these on every push.

## Not yet

- **The desktop app still uses its own local database.** The phone and the desktop share
  data once the desktop switches to Supabase (the backend sprint). The tables and ids are
  already the same.
- **The app is online only:** every action needs a signal.
- **Admin-only work** (approvals, maintenance sign-off, cancelling logs) is done on the desktop.
