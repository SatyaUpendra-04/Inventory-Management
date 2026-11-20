# ADR-0013: The desktop on the shared database, with personal admin logins

- **Status:** Accepted
- **Date:** 2026-11-20

## Context
Sprint 10 moves the desktop app off its local SQLite file onto the Supabase database the phone app already uses (ADR-0012), so that both apps see the same equipment, projects and flights.

The phone may only call the API functions in `public`, which hold the rules in SQL. The desktop does far more: the registry, people, sites, kits, maintenance, reservations, stock, reports and imports. None of those exist as database functions.

## Decision
1. **The desktop is the administrators' office tool.** Pilots and surveyors work on the phone. (Product owner's choice: option A.)
2. **Each administrator has a personal database login,** `ims_desk_<username>`:
   - It is a member of the `ims_desktop` group, which may select, insert and update the `ims` tables. It may never delete; ledgers and history are append-only.
   - Row level security admits the login only while the IMS person with that username is an active administrator (`ims.desktop_admin()`, using `session_user`). Deactivating someone in IMS locks them out at once.
   - Only the project owner creates, resets and removes logins, with `ims.add_desktop_login`, `ims.remove_desktop_login` and `ims.desktop_logins`.
   - Nothing is stored on the PC. The password is typed at sign-in and kept in memory until sign-out.
3. **The desktop keeps its Python rules and repositories.**
   - The SQLite repositories take their tables as a parameter.
   - On PostgreSQL, each column carries a converter (`PgValue`) between the repositories' strings and the real types (uuid, date, timestamptz, numeric, arrays, jsonb). The very same, tested repository code runs on both databases.
   - The storage contract tests run against the in-memory store, SQLite and PostgreSQL.
4. **Sign-in opens the database session first.** `AuthProvider.open_session` connects with the person's login before their record is read. The local provider needs no session.
5. **Backups.** Settings > Data > "Back up now" copies every table into an ordinary desktop database file. The administrator who made it can open it offline with the same password. `ims restore` copies a backup into an empty project as the owner, and rows already there are kept.
6. **People's phone sign-ins.** Adding a person or resetting their password on the desktop calls `ims.set_app_password` (owner-run, admin-only), which creates or updates their Supabase Auth email account (confirmed, no mail) and links it. The service key stays in Supabase.
7. **Connecting.** `ims connect --host … --project-ref …` remembers the database location (no secrets) in the settings file; `ims use-local` goes back to the file on this PC.

## Consequences
- The rules exist in Python (desktop) and SQL (phone) on the same tables. Both are tested, and the SQL keeps the Python wording. A rule change must still be made in both places.
- An administrator's login can do at the table level what the desktop can do, but no more than an administrator may do anyway, and never delete.
- Files (profile pictures, licence copies, certificates) live in the `ims.files` table (migration 12), named by content hash, cached on each PC. Supabase Storage was not used: its access rules work with Supabase Auth users, not the desktop's database logins, and the files are small (5-10 MB at most). If volumes grow large, move `content` to Storage and keep the table as the index.
- Supabase checks links between records (a project's pilot must exist), which the SQLite file did not. The desktop reports such a refusal as "refers to a record that does not exist".

## Alternatives considered
- **Option B: the desktop calls API functions like the phone.** One copy of the rules and the tightest security, but every desktop feature would first need a new SQL function. That is many weeks of work. Kept as a later step, feature by feature, if needed.
- **One shared desktop database password:** simpler, but it could not be revoked per person and would sit on every PC. Rejected.
