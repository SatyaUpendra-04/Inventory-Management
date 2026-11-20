# Inventory Management

Desktop application for managing drone and survey (GNSS/DGPS) equipment, batteries, GCP banner stock, pilots, surveyors, projects, reservations and maintenance.

- **Desktop** (administrators): Python 3.13 + PySide6, Windows
- **Phone** (pilots and surveyors): IMS Field, Expo / React Native, Android 10+ (`IMS-app/`)
- **Data:** one shared Supabase (PostgreSQL) database; the desktop can also run on a local file
- **Roles:** Admin, Pilot (DGCA licence required), Surveyor

**Start here:** [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md) — setting up, how it fits together,
moving data between databases, releasing, maintenance and troubleshooting.

| Document | For |
|---|---|
| [docs/USER_GUIDE_ADMIN.md](docs/USER_GUIDE_ADMIN.md) | administrators using the desktop |
| [docs/USER_GUIDE_CREW.md](docs/USER_GUIDE_CREW.md) | pilots and surveyors using the phone |
| [docs/UAT_PLAN.md](docs/UAT_PLAN.md) | the trial with real users before go-live |
| [docs/GO_LIVE.md](docs/GO_LIVE.md) | the go-live day checklist |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/adr/](docs/adr/) | design and decisions |
| [docs/SPRINT_PLAN.md](docs/SPRINT_PLAN.md) | the roadmap |

## Development setup

Requires [uv](https://docs.astral.sh/uv/). It installs the right Python version and every dependency from the lock file.

```bash
uv sync
```

Run the app:

```bash
uv run python -m ims
```

Or double-click `run.bat`.

## Quality checks (the same ones CI runs)

```bash
uv run ruff check .
uv run ruff format --check .
uv run mypy
uv run lint-imports
uv run pytest --cov
```

## Configuration

Settings come from environment variables; none are required for development.

| Variable | Default | Meaning |
|---|---|---|
| `IMS_ENVIRONMENT` | `development` | `development`, `test` or `production` |
| `IMS_BACKEND` | `sqlite` | `sqlite`, `sharepoint` or `supabase` |
| `IMS_DATA_DIR` | per-user app data folder | Where local data is stored |
| `IMS_LOG_DIR` | per-user log folder | Where `ims.log` is written |
| `IMS_LOG_LEVEL` | `INFO` | Logging level |
| `IMS_DB_HOST`, `IMS_DB_PORT`, `IMS_DB_PROJECT_REF`, `IMS_DB_NAME` | (none), 5432, (none), `postgres` | Where the shared database is (backend `supabase`) |

`ims connect` and `ims use-local` save the backend and database location in a settings
file (environment variables still win). Passwords are never saved: each administrator
types theirs at sign-in.

### Using the shared database (Supabase)

The desktop is the administrators' tool; pilots and surveyors use the phone app. Both
work on one database (docs/adr/0013-desktop-on-supabase.md).

1. In the Supabase SQL Editor, run the new migrations
   `IMS-app/supabase/migrations/20261120000010_desktop_logins.sql`,
   `20261120000011_app_passwords.sql` and `20261120000012_shared_files.sql`.
2. Give each administrator a desktop login (their IMS username, a password of 12+
   characters; tell them the password in person). In the SQL Editor:
   `select ims.add_desktop_login('priya', 'their-own-long-password');`
   Run it again to reset a password. `select * from ims.desktop_logins();` lists them;
   `select ims.remove_desktop_login('priya');` takes one away. Deactivating someone in
   IMS also locks their desktop login straight away.
3. Find the connection details: Supabase dashboard > **Connect** > **Session pooler**.
   Note the host (`aws-0-<region>.pooler.supabase.com`) and the project ref (the part
   after `postgres.` in the user name).
4. On each administrator's PC, once:
   `uv run ims connect --host aws-0-ap-south-1.pooler.supabase.com --project-ref <ref>`
5. Start the app and sign in with the IMS username and the desktop password.
6. **Settings > Data > Back up now** saves a full copy in a dated folder under the data
   folder. To open a copy offline: set `IMS_BACKEND=sqlite` and `IMS_DATA_DIR` to the
   backup's folder, and sign in with the same password. `uv run ims restore <file>
   --database-url <owner connection string>` copies a backup into an empty project.

**Pictures and certificates** (profile pictures, licence copies, calibration certificates)
are stored in the shared database, so every administrator and the phone see them. Each
PC keeps a copy as a cache; a file that was only on one PC is shared the first time it is
opened there. Backups include them (a `files` folder next to the backup).

**Adding people.** On the shared database, *People > Add person* and *Reset password* set
the person's phone sign-in: the account is created (or updated) with the temporary
password shown, so they can sign in to the phone app at once with their work email, and
change it under Me. Desktop logins for administrators are still given by the owner
(step 2).

`uv run ims use-local` goes back to the database file on this PC.
