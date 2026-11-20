# Go-live checklist

Do these in order, on one day, after UAT is signed off (`UAT_PLAN.md`). Tick each box.

## 1. Versions

- [ ] Desktop version set to **1.0.0** in `pyproject.toml`, then `uv sync`.
- [ ] Phone version set to **1.0.0** and `versionCode` to **10** in `IMS-app/app.json`.
- [ ] `CHANGELOG.md` has a 1.0.0 entry; everything committed.

## 2. The shared database (Supabase)

- [ ] Plan: **Pro** (daily backups, no pausing). Region: Mumbai.
- [ ] All migrations in `IMS-app/supabase/migrations` have been run, in name order.
- [ ] Authentication settings: sign-ups **off**, minimum password length 12 with all
      character kinds, secure password change on, leaked-password protection on.
- [ ] A final backup of the UAT data (*Settings → Data → Back up now*), kept safely.
- [ ] Test data removed: run `IMS-app/supabase/poc/poc_remove_all_data.sql`
      (it asks for its own confirmation). Delete the test sign-in accounts under
      *Authentication → Users* (admin@, ravi@, sunil@, anita@example.com).
- [ ] Desktop logins of test people removed: `select * from ims.desktop_logins();`
      then `select ims.remove_desktop_login('<username>');` for each test one.

## 3. Real data

- [ ] The first real administrator: in the SQL editor, insert their IMS person (or keep
      one from UAT), then `select ims.add_desktop_login('<username>', '<password>');`.
- [ ] They sign in to the desktop and add: sites, people (each gets a phone password),
      equipment (*Equipment → Import* with the Excel template), kits, papers (UIN,
      insurance, calibration), GCP banner stock.
- [ ] Every other administrator gets a desktop login from the owner.

## 4. Releases

- [ ] Desktop: `packaging\build_installer.ps1 -DownloadBase <where you will host it>`,
      upload `IMS-Setup-1.0.0.exe` and `latest.json`, and set `update_url` on each PC
      (or `IMS_UPDATE_URL`).
- [ ] Code-signing: sign `IMS-Setup-1.0.0.exe` with your company certificate (see the
      developer guide), so Windows shows your name instead of a warning.
- [ ] Phone: release key made once (`IMS-app\scripts\make-release-key.ps1`) and **backed
      up**; `IMS-app\scripts\build-release.ps1` builds the APK and the Play bundle.
- [ ] Phone app distributed: Google Play (internal testing or closed track for the
      company), or the APK shared directly.

## 5. Every PC and phone

- [ ] Desktop installed, `IMS.exe connect --host … --project-ref …`, sign-in screen says
      *shared database*.
- [ ] Phones: old test app removed, release app installed, each person signed in and
      changed their password.

## 6. After go-live

- [ ] Weekly *Back up now* on one admin PC (and Supabase's own daily backups).
- [ ] Monthly: check Supabase usage (database size, bandwidth) on the dashboard.
- [ ] Watch the Alerts page daily for the first two weeks.
- [ ] Keep the developer guide (`DEVELOPER_GUIDE.md`) with the project.
