# IMS developer guide

This guide is for whoever maintains IMS next, written for someone new to the project
(and fairly new to these tools). Read sections 1-3 first; the rest is reference.

**Contents**

1. [What IMS is](#1-what-ims-is)
2. [Setting up a developer PC](#2-setting-up-a-developer-pc)
3. [Running everything](#3-running-everything)
4. [How the code is organised](#4-how-the-code-is-organised)
5. [The database](#5-the-database)
6. [Making a change, step by step](#6-making-a-change-step-by-step)
7. [Moving data between databases (migrations of data)](#7-moving-data-between-databases)
8. [Releasing new versions](#8-releasing-new-versions)
9. [Looking after the system (maintenance)](#9-looking-after-the-system)
10. [Troubleshooting](#10-troubleshooting)
11. [Rules and conventions](#11-rules-and-conventions)
12. [Glossary](#12-glossary)

---

## 1. What IMS is

IMS (Inventory Management System) tracks drone and survey equipment for a mining survey
company: what each item is, where it is, whether it may be used (maintenance, defects,
papers, battery health), which project it is on, every flight and survey session, and who
did what.

It has **two apps and one database**:

```
   Administrators                     Pilots and surveyors
   ┌───────────────────────┐          ┌────────────────────────────┐
   │ Desktop app (Windows)  │          │ Phone app "IMS Field"       │
   │ Python, Qt Quick (QML) │          │ Expo / React Native, Android │
   └──────────┬────────────┘          └──────────────┬─────────────┘
              │ personal database login               │ Supabase Auth (email + password)
              │ (ims_desk_<username>)                 │ calls API functions only
              ▼                                        ▼
        ┌──────────────────────────────────────────────────────┐
        │ Supabase (PostgreSQL, Mumbai)                          │
        │  schema "ims": all tables (private)                    │
        │  schema "public": the API functions the phone may call │
        └──────────────────────────────────────────────────────┘
```

* The **desktop** is the administrators' office tool. It holds the business rules in
  Python and talks to the database tables directly, through its storage layer.
* The **phone** may only call API functions (SQL functions in `public`). The rules it needs
  (check-out readiness, DGCA licence, grounding ...) are written in SQL there.
* The rules therefore exist **twice** (Python and SQL). Both are tested, and the SQL keeps
  the Python wording. A rule change must be made in both places.

The desktop can also run on a **local file** (SQLite) with no internet: that is how it was
built and tested, and how a backup is opened offline.

Key decisions are written down as ADRs in `docs/adr/` (Architecture Decision Records).
The most important: 0001 (hexagonal architecture), 0012 (phone app and Supabase),
0013 (desktop on Supabase).

---

## 2. Setting up a developer PC

### 2.1 Tools

| Tool | Used for | Install |
|---|---|---|
| **Git** | version control | git-scm.com |
| **uv** | Python and its packages (it installs Python 3.13 for you) | `pip install uv`, or docs.astral.sh/uv |
| **Node.js 24** | the phone app | nodejs.org |
| **Android Studio** | building the phone app (SDK, NDK, CMake 3.31+, Java) | developer.android.com/studio |
| **Inno Setup 6** | building the Windows installer | jrsoftware.org |
| A code editor | VS Code or PyCharm | |

On the original developer PC, `uv` is **not on the PATH**; it lives at
`%APPDATA%\Python\Python314\Scripts\uv.exe`. If `uv` is "not recognised", use that full
path, or add the folder to PATH.

### 2.2 Getting the code

```powershell
git clone <repository URL> "D:\Coding Projects\IMS"
cd "D:\Coding Projects\IMS"
uv sync                      # desktop: makes .venv with Python 3.13 and all packages
cd IMS-app
npm ci                       # phone: installs exactly the locked packages
```

### 2.3 Secrets (never commit these)

| What | Where | Notes |
|---|---|---|
| Supabase URL + publishable key (phone) | `IMS-app/.env.local` | public by design; git-ignored anyway |
| Desktop database location | `%LOCALAPPDATA%\IMS\settings.json` | written by `ims connect`; no passwords |
| Desktop passwords | typed at sign-in | never stored |
| Phone release key | `%USERPROFILE%\.ims\ims-release.jks` + `%USERPROFILE%\.gradle\gradle.properties` | **back up**; see 8.2 |
| Supabase database password, service key | Supabase dashboard only | never in code, chat or files |

`IMS-app/.env.local` looks like:

```
EXPO_PUBLIC_SUPABASE_URL=https://<project-ref>.supabase.co
EXPO_PUBLIC_SUPABASE_ANON_KEY=<publishable key>
```

---

## 3. Running everything

### 3.1 The desktop app

```powershell
uv run ims                   # or double-click "Start IMS.bat"
```

Which database it opens depends on the settings (section 5.6):

```powershell
uv run ims connect --host aws-0-ap-south-1.pooler.supabase.com --project-ref <ref>   # shared database
uv run ims use-local                                                                  # file on this PC
```

The sign-in screen says **shared database** or **this PC**, so you always know.
For development you can override with environment variables, e.g. a throw-away local file:

```powershell
$env:IMS_BACKEND = "sqlite"; $env:IMS_DATA_DIR = "$env:TEMP\ims-dev"; uv run ims
```

On a fresh local file the app asks you to create the first administrator.

### 3.2 The phone app

```powershell
cd IMS-app
npx expo start               # then press "a" for an Android emulator, or use a dev build
```

The app uses native modules (camera, secure store, haptics, storage), so Expo Go is not
enough: build a development APK once (section 8.2 builds a release APK the same way).

### 3.3 The tests (run them before every commit)

**Desktop** (about 6 minutes):

```powershell
uv run ruff check .          # style and common bugs
uv run ruff format --check . # formatting
uv run mypy                  # types
uv run lint-imports          # the layer rules (section 4.1)
uv run pytest -q             # all tests
```

**Desktop on PostgreSQL** (storage contract, sign-in, backups, files): these run only when
`IMS_TEST_PG_URL` points at a PostgreSQL server where you may create databases. CI uses a
postgres:16 service. Locally, start one with pgserver (it needs Python 3.12):

```powershell
uv run --no-project --python 3.12 --with pgserver --with "psycopg[binary]" python -c "import pgserver,tempfile,time; s=pgserver.get_server(tempfile.mkdtemp(), cleanup_mode='stop'); print(s.get_uri()); time.sleep(10**9)"
# in another window, with the printed URL:
$env:IMS_TEST_PG_URL = "postgresql://postgres:@127.0.0.1:<port>/postgres"
uv run pytest -q tests/contract tests/integration/test_postgres_storage.py
```

**Database (SQL functions)** (about 1 minute):

```powershell
cd IMS-app\supabase\tests
uv run --no-project --python 3.12 --with pgserver --with "psycopg[binary]" --with pytest python -m pytest -q -c pytest.ini
```

**Phone**:

```powershell
cd IMS-app
npx tsc --noEmit             # types
npx expo lint                # lint
npx jest                     # tests
```

---

## 4. How the code is organised

### 4.1 The desktop: hexagonal architecture

```
src/ims/
  domain/        the business rules, pure Python (no database, no UI, no internet)
  application/   the use cases ("check out", "log a flight"): load, apply rules, save
  ports/         interfaces the application needs (storage, auth, files, clock, updates)
  adapters/      the real implementations of the ports:
                   sqlite/    local file (SQLAlchemy + Alembic)
                   postgres/  the shared Supabase database (reuses the sqlite repositories)
                   memory.py  in-memory storage for tests
                   files.py, local_auth.py, updates.py, system_clock.py
  ui/            Qt Quick screens (qml/) and their view models (viewmodels/)
  main.py        the composition root: reads settings, picks adapters, starts the UI
```

The rule (checked by `lint-imports`): **ui → application → ports → domain**, never the
other way, and only `main.py` may import adapters. So the business rules never depend on
the database or the screen, and swapping the database is an adapter change.

Important pieces:

* `ports/repository.py` — the `Storage` bundle: one repository per kind of record, with the
  rules every adapter must follow (versions, append-only ledgers). The **contract tests**
  in `tests/contract` run the same checks against memory, SQLite and PostgreSQL.
* `application/runner.py` — `CommandRunner`: every change runs as a command with an id, is
  idempotent (a retry does not repeat it) and is written to the audit log.
* `application/preload.py` — a read-only view that loads each ledger once for all
  equipment. On the shared database every query crosses the internet (~0.1 s), so screens
  that look at all equipment (alerts, dashboard) use it. **Use it for any new screen that
  loops over all items**, or it will be slow (section 10).
* `ui/tasks.py` — `TaskQueue`: storage work runs off the UI thread. Two lanes: the main lane
  (saves, opening a record; buttons wait for it via `Tasks.busy`) and the background lane
  (`submit(..., background=True)`: page refreshes). Never put a page refresh on the main
  lane, or buttons wait behind it.

### 4.2 The phone

```
IMS-app/
  src/app/        screens; the file path is the route (Expo Router). (tabs)/ are the tabs.
  src/lib/        api.ts (one typed function per database function), outbox (offline),
                  flights, cart, passport, history (pure helpers, unit-tested)
  src/ui/         theme (colours), components, blocks (hero, stats, timeline), charts, motion
  src/auth/       sign-in, session, app lock
  supabase/
    migrations/   the database, in order (section 5)
    poc/          test data, and the script that removes all data
    tests/        pytest tests of the SQL functions
  plugins/        Expo config plugins (release signing)
  scripts/        release key and release build scripts
```

The `android/` folder is **generated** (`npx expo prebuild`); never edit it by hand. Change
`app.json` or a plugin instead.

---

## 5. The database

### 5.1 Migrations: the only way to change it

`IMS-app/supabase/migrations/*.sql` run **in name order**. Rules:

1. **Never edit a migration that has run** on the real database. Add a new file instead.
2. Name new ones with the next number: `20261120000013_what_it_does.sql`.
3. To change a function, write `create or replace function` in the new migration (for a
   changed parameter list: `drop function` the old signature first, then grant again).
4. New tables: enable row level security, `revoke all ... from public`, and if the desktop
   needs it: `grant select, insert, update ... to ims_desktop` plus a `desktop_admin`
   policy (copy migration 12). Never grant delete.
5. Add a test in `IMS-app/supabase/tests/`.
6. Running on Supabase: *SQL Editor*, paste the whole file, **click at the end so nothing
   is selected** (the editor runs only the selection), Run. If it warns about row level
   security, choose **Run without RLS** (the file sets RLS itself).

The desktop's local SQLite file has its **own** migrations (Alembic, in
`src/ims/adapters/sqlite/migrations/versions`), applied automatically at start with a
backup first. A new column usually needs **both**: an Alembic migration and a Supabase
migration, plus `src/ims/adapters/postgres/column_types.py` (section 6.3).

### 5.2 What is in it

| Migration | Adds |
|---|---|
| 01 schema | all tables in schema `ims`, locked down |
| 02 rules | the rules as SQL helper functions |
| 03 api | the phone's API functions |
| 04 reference data | item types, kit templates, maintenance programme, battery limits (generated by `generate_reference_data.py` from the Python definitions) |
| 05 accounts | linking Supabase sign-ins to IMS people (`ims.link_accounts`) |
| 06-09 | check-out cart, flight numbers, item passport, history/people/alerts |
| 10 desktop logins | `ims_desktop` group, `ims.add_desktop_login`, RLS policies |
| 11 app passwords | `ims.set_app_password`: the desktop sets phone sign-ins |
| 12 shared files | `ims.files`: pictures and certificates |

### 5.3 Security model (who can do what)

* **Phone users** (Supabase Auth, role `authenticated`): may call only the functions in
  `public` (listed in `tests/test_security.py`). Every function checks the person and
  their role, validates input and locks rows. Tables are invisible to them.
* **Desktop logins** (`ims_desk_<username>`, members of `ims_desktop`): select, insert,
  update on `ims` tables, never delete; row level security lets them in only while their
  IMS person is an **active administrator**.
* **Owner** (`postgres`, the SQL editor): everything; the only one who can create desktop
  logins and run restores.

Owner commands for desktop logins:

```sql
select ims.add_desktop_login('priya', 'a long password');   -- create, or reset the password
select * from ims.desktop_logins();                         -- list
select ims.remove_desktop_login('priya');                   -- remove
```

### 5.4 Test data

* `supabase/demo/demo_presentation_data.sql` — the **presentation data**: 11 people (all
  with phone sign-ins and the demo password; Priya and Arjun with desktop logins), 6 sites,
  ~70 items, 4 kits, 6 projects with four months of flights, defects in every state, a live
  check-out and reservations. How to load it and a demo walk-through:
  `supabase/demo/DEMO_DATA.md`. Tested by `supabase/tests/test_demo_data.py` and, through
  the desktop's own models, `tests/integration/test_postgres_storage.py`.
* `supabase/poc/poc_test_data.sql` — the smaller original test set.
* `supabase/poc/poc_remove_all_data.sql` — removes **all** IMS data, the linked phone
  sign-ins and every desktop login (asks for confirmation; keeps reference data). Use it
  before loading demo data and before go-live.

### 5.5 Phone sign-ins

The phone signs in with Supabase Auth (email + password). An IMS person and their sign-in
are linked by `ims.users.auth_user_id`. Ways to create the sign-in:

* the desktop's *Add person* / *Reset password* (calls `ims.set_app_password`) — normal way;
* the Supabase dashboard (*Authentication → Users → Add user*, auto-confirm), then
  `select * from ims.link_accounts();`.

### 5.6 Desktop settings

`Settings` (`src/ims/settings.py`) come from defaults, then
`%LOCALAPPDATA%\IMS\settings.json`, then `IMS_*` environment variables (which win):

| Setting | Meaning |
|---|---|
| `backend` | `sqlite` (file on this PC) or `supabase` (shared) |
| `db_host`, `db_port`, `db_project_ref`, `db_name` | where the shared database is |
| `data_dir` | local file, file cache, backups (default `%LOCALAPPDATA%\IMS`) |
| `log_dir`, `log_level` | where `ims.log` goes |
| `update_url` | HTTPS link to `latest.json` for the update check (empty: off) |

---

## 6. Making a change, step by step

### 6.1 The usual loop

1. `git pull`, create a branch.
2. Change the code **and** its tests.
3. Run the checks (3.3).
4. Commit with a message that says what and why.
5. If the database changed: run the new migration on Supabase (5.1) **before** installing
   the new apps.

### 6.2 Example: a new rule ("batteries older than 3 years need a check")

1. Domain: write the rule as a function in `src/ims/domain/batteries.py`, with unit tests in
   `tests/unit`.
2. Application: use it where the decision is made (e.g. `application/airworthiness.py`).
3. Phone/SQL: if the phone must enforce it too, add it to the SQL helper (e.g.
   `ims.battery_state`) in a **new** migration, with the same wording, and a test in
   `IMS-app/supabase/tests`.
4. UI: show it (view model + QML on desktop; `src/app` + `src/lib` on the phone).

### 6.3 Example: a new column (e.g. `assets.colour`)

1. Domain model: add the field.
2. SQLite: `src/ims/adapters/sqlite/schema.py` + a new Alembic migration in
   `migrations/versions` (copy the last one's shape).
3. Repositories: read/write it in `adapters/sqlite/repositories.py` (the PostgreSQL adapter
   reuses this code).
4. Supabase: a new migration `alter table ims.assets add column colour text not null default ''`.
5. If the column is not plain text in PostgreSQL (uuid, date, numeric, array, jsonb), add
   it to `adapters/postgres/column_types.py`. `test_the_column_map_matches_the_database`
   tells you if you forgot.
6. Phone: if it shows it, return it from the API function (new migration) and add it to
   `src/lib/types.ts`.

---

## 7. Moving data between databases

All IMS data is the `ims` schema plus the phone sign-ins in Supabase Auth. The tools:

* **Back up now** (desktop, *Settings → Data*): copies every table from the shared
  database into an ordinary desktop file (`ims.sqlite3`) in a dated folder, with the
  shared files in `files\` next to it. (`adapters/postgres/backup.py`)
* **`ims restore <file> --database-url <owner connection string>`**: copies such a file
  (with its `files\` folder) into a shared database, as the owner. Rows already there are
  kept, so it is safe to run twice.
* The desktop's own local database is the **same format** as a backup.

Get the owner connection string from Supabase: *Connect → Direct → Session pooler*, user
`postgres.<ref>`, with the database password (from the dashboard; keep it out of files).

### 7.1 From the local file (one PC) to Supabase

1. Run all migrations on the new Supabase project.
2. On the PC with the data, close the app.
3. Restore the local file (and its files folder) into Supabase:
   ```powershell
   uv run ims restore "$env:LOCALAPPDATA\IMS\ims.sqlite3" --database-url "postgresql://postgres.<ref>:<password>@aws-0-ap-south-1.pooler.supabase.com:5432/postgres"
   ```
   Pictures and certificates from `%LOCALAPPDATA%\IMS\files` are uploaded too. (Any file
   missed is also shared automatically the first time it is opened on that PC.)
4. Give each administrator a desktop login (5.3) and run `ims connect` on each PC.
5. People need phone sign-ins: *People → Reset password* for each (5.5).

### 7.2 From Supabase to a local file (offline copy, or leaving Supabase)

*Settings → Data → Back up now*, then open it offline:

```powershell
$env:IMS_BACKEND = "sqlite"; $env:IMS_DATA_DIR = "<backup folder>"; uv run ims
```

Sign in with the desktop password of the person who made the backup.

### 7.3 From one Supabase project to another (moving region, a new account, a test copy)

Option A — with IMS's own tools (simplest):
1. New project: run all migrations.
2. On a desktop connected to the **old** project: *Back up now*.
3. `ims restore <backup>\ims.sqlite3 --database-url <new owner connection string>`.
4. Recreate desktop logins on the new project (5.3); `ims connect` each PC to the new one.
5. Phone sign-ins are **not** in the backup (passwords never leave Supabase Auth): give
   everyone a new password with *Reset password*, and update `.env.local` (new URL and
   key), then build and install a new phone app.

Option B — a full PostgreSQL copy (keeps phone passwords), using the Supabase CLI:
```powershell
npx supabase db dump --db-url "<old owner url>" -f roles.sql --role-only
npx supabase db dump --db-url "<old owner url>" -f schema.sql
npx supabase db dump --db-url "<old owner url>" -f data.sql --use-copy --data-only
# restore into the new project (psql from PostgreSQL client tools):
psql "<new owner url>" -f roles.sql -f schema.sql -c "SET session_replication_role = replica" -f data.sql
```
Then check `select count(*) from ims.assets;` on both. Follow Supabase's current
"Backup and Restore using the CLI" guide; it changes over time.

### 7.4 To a database that is not Supabase

* The **desktop** works with any PostgreSQL 15+: run the migrations (they expect the
  Supabase roles `anon`, `authenticated`, the `auth` schema and pgcrypto in `extensions`;
  `IMS-app/supabase/tests/supabase_stub.sql` shows the minimum), create desktop logins,
  `ims connect --host <host> --project-ref ""`.
* The **phone** needs Supabase's sign-in and API layer (GoTrue + PostgREST). Use Supabase
  self-hosted (Docker) if leaving the hosted service.
* **SharePoint (Plan A)** was the alternative backend: it would be a new adapter behind
  the same `Storage` port, passing the contract tests. Not built.

### 7.5 After any move

- [ ] Row counts match (assets, users, sorties, defects).
- [ ] Sign in on desktop and phone; open an item with history and a picture.
- [ ] Make a backup on the new database.

---

## 8. Releasing new versions

Version numbers: `MAJOR.MINOR.PATCH`. Desktop: `pyproject.toml` (`version`), then
`uv sync`. Phone: `IMS-app/app.json` (`expo.version`, and `android.versionCode` + 1 every
release — Android refuses an update with the same or a lower code).

### 8.1 Desktop installer

```powershell
powershell -ExecutionPolicy Bypass -File packaging\build_installer.ps1 -DownloadBase "https://<where you host it>"
```

This makes `dist\IMS\` (PyInstaller, `packaging\ims.spec`), `dist\IMS-Setup-<v>.exe`
(Inno Setup, `packaging\ims.iss`) and `dist\latest.json`.

* **Code signing** (so Windows shows your company instead of "unknown publisher"): buy a
  code-signing certificate (OV or EV) from a certificate authority, then
  `signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 /a dist\IMS-Setup-<v>.exe`
  (signtool comes with the Windows SDK). Sign `dist\IMS\IMS.exe` before running Inno Setup
  too, for the best result.
* **Update check**: upload the installer and `latest.json` (any HTTPS address the PCs can
  reach: a GitHub release, SharePoint, a web server), and set `update_url` in each PC's
  `settings.json` (or `IMS_UPDATE_URL`). *Settings → About* then offers new versions.
* Installing over an old version keeps settings and data (`%LOCALAPPDATA%\IMS`).
* If PyInstaller misses a file at run time (a "module not found" or a missing QML screen
  in the installed app only), add it to `packaging/ims.spec` (`datas` or `hiddenimports`).

### 8.2 Phone app

1. **Once:** make your release key and **back it up** (losing it means you can never
   update the installed app):
   ```powershell
   cd IMS-app
   powershell -ExecutionPolicy Bypass -File scripts\make-release-key.ps1
   ```
2. **Each release:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1
   ```
   It copies the project to a short folder (`D:\imsb`, because of Windows path limits),
   builds, and leaves `dist-apk\IMS-Field-<v>.apk` (install directly) and `.aab` (Google
   Play). It signs with your release key if step 1 was done, else with the debug key
   (testing only; the debug key is the same on every PC, so it is not safe for real use).
3. Distribute: Google Play Console (internal or closed testing track for company staff),
   or share the APK (users must allow installing from that source).

Note: the first release-key build cannot be installed over the test APK (different
key); uninstall the test app first.

---

## 9. Looking after the system

| How often | What |
|---|---|
| Daily (first weeks) | Look at *Alerts* on the desktop. |
| Weekly | *Settings → Data → Back up now*; keep the last 8. |
| Monthly | Supabase dashboard: database size, egress, auth users; check that Supabase's daily backups exist (Pro plan). |
| Every 3 months | Restore a backup into a **spare** Supabase project and open it (7.3, Option A): a backup you never restored is not a backup. |
| Every 3 months | Update dependencies (below), run all tests, release. |
| When someone leaves | Deactivate them under *People* (blocks phone and desktop at once); `ims.remove_desktop_login` if they were an admin. |
| When a laptop is lost | Deactivate the person; reset their password; remove and re-add their desktop login. |

**Updating dependencies**

```powershell
uv lock --upgrade; uv sync            # desktop packages
uv run pip-audit                      # known vulnerabilities (CI runs this too)
cd IMS-app
npx expo install --fix                # phone packages matching the Expo SDK
npm audit
```

Expo releases a new SDK about three times a year. Upgrading an SDK is a project of its
own: follow Expo's upgrade guide for that version, then rebuild and test on a phone.

**Logs**

* Desktop: `%LOCALAPPDATA%\IMS\Logs\ims.log` (JSON lines; each line has `event` and
  `level`). Ask users to send it with any error report.
* Database: Supabase dashboard → *Logs* (Postgres, Auth, API).

---

## 10. Troubleshooting

### 10.1 Desktop

| Problem | Cause | Fix |
|---|---|---|
| Sign-in says "wrong password" but the password is right | The app is on **this PC** (local file), not the shared database (look under "Sign in") | Run `ims connect …` **as the user** (in their own PowerShell; settings written by a sandboxed tool may land elsewhere), restart the app |
| "Only active administrators can use the desktop app" | The person is not an active admin, or has no desktop login | Check *People*; `select * from ims.desktop_logins();` |
| "Cannot reach the IMS database" | No internet, wrong host, or Supabase paused (free plan pauses after a week idle) | Check the network; the host in `settings.json`; the project in the dashboard |
| Buttons stay greyed for long | A save is waiting behind slow work | Page refreshes must use `background=True` (4.1); slow pages must use `preloaded()` |
| A new screen is very slow on the shared database | It queries once per item (each ~0.1 s over the internet) | Load all rows once: `preloaded(storage)` or the repositories' `by_asset()` |
| "Something went wrong. The details are in the log file." | An unexpected error | Read `ims.log`; errors from the database rules arrive as clear messages |
| "This … refers to a record that does not exist" | Supabase checks links (e.g. a project's pilot must exist); the local file did not | Create the linked record first |
| `uv` is not recognised | uv not on PATH | Use `%APPDATA%\Python\Python314\Scripts\uv.exe` |
| Installed app misses a screen or module | PyInstaller did not bundle it | Add to `packaging/ims.spec` |

### 10.2 Phone

| Problem | Cause | Fix |
|---|---|---|
| A person added on the desktop cannot sign in | No Supabase sign-in yet (before migration 11) | *People → Reset password* (creates it) |
| "No connection" | No signal | Field work is saved in the outbox; check-out needs signal |
| A saved action shows "Not recorded" | The server refused it later (e.g. item grounded) | Read the reason, sort it out, then *Remove* |
| The app will not install over the old one | Signed with a different key | Uninstall the old app first (only when switching from test to release key) |

### 10.3 Building

| Problem | Cause | Fix |
|---|---|---|
| Android build fails with paths too long / "Filename longer than 260 characters" | Windows path limit | Build from a short folder (`scripts\build-release.ps1` does it) |
| CMake/ninja errors on long paths | Old CMake (3.22) ships an old ninja | Install CMake 3.31+ in Android Studio's SDK manager; the script picks the newest |
| "Invalid file path" in Gradle | Backslashes in `local.properties` | Use forward slashes and escape the colon: `C\:/Users/...` |
| pgserver will not install | No wheels for Python 3.13 | Run it with `--python 3.12` (3.3) |
| Test PostgreSQL: "pgcrypto is not available" | pgserver ships without it | The test stub falls back to a stand-in automatically; real Supabase has pgcrypto |

### 10.4 Supabase

| Problem | Fix |
|---|---|
| "Potential issue detected … Run without RLS / Run and enable RLS" | Choose **Run without RLS** (the migrations enable RLS themselves) |
| `syntax error at or near …` on a correct script | Something was selected: the editor ran only the selection. Click at the end, Run again |
| Changed a desktop password, still refused for a minute | The connection pooler caches; wait a minute |
| Session pooler not visible under *Connect* | *Connect → Direct → (method) Session pooler* |
| Nobody can sign in (desktop or phone) after a week or more unused; `<ref>.supabase.co` "could not be resolved" | The free plan **paused** the project. Dashboard → the project → **Restore project** (data is kept for 90 days). The *Keep the database awake* workflow (`.github/workflows/keep-alive.yml`, calls `public.keep_alive()` several times, every 6 hours) makes this less likely, but Supabase does not publish how much activity is enough: only a paid plan is never paused. It needs the repository secrets `SUPABASE_URL` and `SUPABASE_ANON_KEY` and migrations 13 and 14. If a run fails, GitHub emails the owner. GitHub stops scheduled jobs in a repository with no commits for 60 days: re-enable it under *Actions* when warned |

---

## 11. Rules and conventions

* **Commit or push only working code**: all checks in 3.3 green. CI (`.github/workflows/ci.yml`)
  runs them on every push, including the PostgreSQL job.
* **Tests with every change.** Use temporary folders and test databases; never the real
  data (`%LOCALAPPDATA%\IMS`) or the real Supabase project.
* **Never** put the service key, database password, or any user password in code,
  settings files, logs or commit messages.
* **Database changes only through new migration files** (5.1).
* **Wording**: plain English, sentence case, short sentences; the same words on desktop,
  phone and SQL messages.
* **Commit messages**: a short title line, then what changed and why, in plain words.
* Rounding: half away from zero (matches PostgreSQL `round`).
* Dates travel as ISO text (`2026-11-20`); times are stored in UTC and shown in IST
  (`Asia/Kolkata`).

---

## 12. Glossary

| Term | Meaning |
|---|---|
| ADR | Architecture Decision Record (`docs/adr`): why something was built this way |
| Adapter | Code that connects a port to a real technology (SQLite, PostgreSQL, files) |
| Alembic | The tool that upgrades the desktop's local SQLite file |
| Command id | A unique id per action, so a retried action runs only once |
| Contract tests | The same storage tests run against every storage adapter |
| CNG | Continuous Native Generation: Expo generates `android/` from `app.json` |
| Deployment | One check-out of equipment to a project |
| DGCA | India's aviation regulator; pilots need its Remote Pilot Certificate |
| GCP | Ground control point (banner) used in surveys; stock is tracked |
| Migration | A numbered script that changes the database structure |
| Outbox | Phone actions saved without signal, sent later |
| Port | An interface the application needs (e.g. `Storage`), defined in `ports/` |
| PPK / RTK | GNSS survey methods; the base receiver is tracked per flight/session |
| RLS | Row level security: PostgreSQL rules on which rows a login may see |
| Sortie | One flight |
| Supabase | Hosted PostgreSQL with sign-in (Auth) and an API layer |
| UAT | User acceptance testing (`docs/UAT_PLAN.md`) |
