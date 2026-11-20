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
   each file into the SQL editor in name order. When an update adds a new migration (for
   example `20261120000006_cart_and_looks.sql`, the check-out cart;
   `20261120000007_flight_numbers.sql`, flight numbers and the flight timer;
   `20261120000008_item_passport.sql`, the item passport; and
   `20261120000009_history_people_alerts.sql`, the item's full history, the People and
   Alerts pages and the administrator's home; `20261120000010_desktop_logins.sql`,
   personal desktop logins for administrators; `20261120000011_app_passwords.sql`,
   phone sign-ins set from the desktop; and `20261120000012_shared_files.sql`, pictures and
   certificates in the database), run only the new files, in name order;
   earlier ones are never edited, and your data stays as it is (7 numbers your existing
   flights in the order they were flown). The SQL editor may warn about row level security: choose
   **Run without RLS**, since the file keeps RLS on.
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

### Presentation data

`supabase/demo/demo_presentation_data.sql` loads a full demo company (11 people who can
all sign in, ~70 items, live and finished projects). Step-by-step guide, sign-ins and a
walk-through: [supabase/demo/DEMO_DATA.md](supabase/demo/DEMO_DATA.md).

### Trying it out with test data (proof of concept)

`supabase/poc/poc_test_data.sql` fills an empty project with a small, realistic set:
three sites, four people, 25 items (two kits), 120 GCP banners, two open projects and
two finished ones with numbered flights, a defect found and fixed, firmware, battery
checks and a calibration (so the charts and history have something to show). Some
items are set up to show the checks working: a drone without insurance, a swollen
battery, a receiver whose calibration has expired, a pilot whose licence expires soon.
The comments at the top of the file list everything.

1. After the migrations, open **SQL Editor > New query**, paste the whole file, press
   **Run**. The last result is a summary (3 sites, 4 people, 25 items, 4 projects ...).
   Running it twice is harmless. If an older version of the test data is loaded, run
   `poc_remove_all_data.sql` first, then this file, to get the history.
2. **Authentication > Users > Add user > Create new user** for each test email
   (`admin@example.com`, `ravi@example.com`, `sunil@example.com`, `anita@example.com`):
   any password of 12+ characters, and tick **Auto Confirm User** (these addresses
   cannot receive mail, so do not use Invite).
3. In the SQL editor: `select * from ims.link_accounts();` (every row should say `linked`).
4. On the phone, sign in as `ravi@example.com`: project PRJ-KJR-2611 is waiting. Check out
   KIT-DRN-01 and KIT-GNS-01 (ready); add DRN-0003, BAT-0005 or GNS-0003 to see them refused.
   Scan `IMS:DRN-0001` for its full history, and sign in as `admin@example.com` for the
   overview, People and Alerts.

Before real use, `supabase/poc/poc_remove_all_data.sql` deletes **all** IMS data (not
only the test data; reference data and settings stay) and cannot be undone. Delete the
test sign-in accounts under Authentication > Users as well.

Never put the **service_role / secret key** in the app, in `.env` files or in chat. The
app needs only the project URL and the **anon / publishable** key.

## No signal (the outbox)

Logging a flight or survey, reporting a defect, recording a battery check and returning
equipment all work without signal. If the phone is offline, the action is **saved on the
phone** ("Saved on this phone") with its command id and sent by itself, in the order it was
made, when there is signal again: on opening the app, every 30 seconds while something
waits, or with **Me > Saved on this phone > Send now**. The server runs each command id
once, so a repeated send never records anything twice. If the server refuses a saved
action when it arrives (say the drone was grounded meanwhile), it stays in the list with
the reason until the person removes it. Each person's outbox is their own; signing out
keeps it for their next sign-in. (src/lib/outbox.ts, src/lib/OutboxProvider.tsx)

## Running the app

```bash
npm install
cp .env.example .env.local     # then fill in the URL and anon key
npx expo run:android           # a development build on a phone or emulator
```

### Release builds

1. **Once:** make your own release signing key, and back it up (it is the app's identity;
   updates must be signed with it): `powershell -ExecutionPolicy Bypass -File scripts\make-release-key.ps1`.
   It lives outside the project (`%USERPROFILE%\.ims\ims-release.jks`, passwords in
   `%USERPROFILE%\.gradle\gradle.properties`); `plugins/withReleaseSigning.js` uses it.
2. **Each release:** raise `expo.version` and `android.versionCode` in `app.json`, then
   `powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1`. It builds in a short
   folder (Windows path limits) and leaves `dist-apk\IMS-Field-<version>.apk` (install
   directly) and `.aab` (Google Play). Without step 1 it signs with the debug key: testing only.

(Expo's build service, `npx eas-cli@latest build -p android`, also works; it keeps its own key.)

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

- **Check-out needs a signal** (it runs the live readiness check). Everything else done in
  the field works without one: see "No signal" above.
- **Admin-only work** (approvals, maintenance sign-off, cancelling logs) is done on the desktop.
