# Presentation data: how to clear the database and load the demo

This explains, step by step, how to **erase all data** from the shared database and load
the **presentation (demo) data**: a realistic company with 11 people, 6 sites, about 70
items of equipment, 4 kits and 6 projects (finished, live and planned), ready to show on
the desktop and on phones. It ends with a suggested walk-through for the presentation.

You need: access to the Supabase dashboard of the project, and the project folder
(`D:\Coding Projects\IMS`).

---

## Part 1 — Before you start

1. **Make a backup** of what is there now (in case you want it back): desktop app →
   *Settings → Data → Back up now*.
2. Make sure **all migrations** have been run (up to
   `20261120000012_shared_files.sql`). If unsure, run any you have not run, in name order
   (Supabase → *SQL Editor*).

## Part 2 — Erase all data

1. Open the file `IMS-app\supabase\poc\poc_remove_all_data.sql` in Notepad or VS Code,
   select everything (**Ctrl+A**) and copy it (**Ctrl+C**).
2. Supabase dashboard → **SQL Editor** → **New query**. Paste (**Ctrl+V**).
3. Click once at the **very end** of the text so **nothing is highlighted** (the editor runs
   only highlighted text when something is selected).
4. Press **Run**. If a box warns about "row level security", choose **Run without RLS**.
5. The result says *"All IMS data removed (and N sign-in accounts, M desktop logins)"*.

What it removes: every person, site, item, kit, project, check-out, flight, survey,
defect, work order, battery check, picture and certificate; the phone sign-in accounts of
those people; and all desktop logins. What it keeps: the kinds of equipment, kit
templates, maintenance programme and battery limits (reference data), and settings.

**It cannot be undone.** That is why Part 1 makes a backup.

> On the phones and desktops, sign out (or close the app) after this: the people they
> were signed in as no longer exist.

## Part 3 — Load the presentation data

1. Open `IMS-app\supabase\demo\demo_presentation_data.sql`, **Ctrl+A**, **Ctrl+C**.
2. Supabase → *SQL Editor* → *New query* → paste.
3. *(Optional)* change the demo password on the line
   `$$ select 'Demo-Field-2026!' $$` near the top (keep the quotes; 12+ characters).
4. Click at the end (nothing highlighted) → **Run** (→ *Run without RLS* if asked).
5. The result is a summary table:

   | what | how_many |
   |---|---|
   | people | 11 |
   | sites | 6 |
   | equipment | about 70 |
   | kits | 4 |
   | projects | 6 |
   | flights | 21 |
   | survey sessions | 6 |
   | defects | 4 |
   | phone sign-ins linked | 11 |
   | desktop logins | ims_desk_arjun, ims_desk_priya |
   | GCP banners in MAIN-STORE | 146 |
   | demo password | Demo-Field-2026! |

Running it a second time changes nothing. If it stops with *"Other IMS data is present"*,
do Part 2 first.

All dates are relative to the day you load it ("3 days ago", "in 9 days"), so load it on
the day of the presentation, or the day before.

## Part 4 — Signing in

Everyone uses the **demo password** (`Demo-Field-2026!` unless you changed it).

| Person | Role | Phone app (email) | Desktop (username) | What they show |
|---|---|---|---|---|
| Priya Sharma | Administrator | priya@demo.example.com | `priya` | Overview, People, Alerts |
| Arjun Mehta | Administrator (equipment officer) | arjun@demo.example.com | `arjun` | Maintenance, work orders |
| Ravi Kumar | Pilot | ravi@demo.example.com | — | Live project in the field, flights today |
| Sunil Patra | Pilot | sunil@demo.example.com | — | Licence expires in 25 days (warning) |
| Deepak Nayak | Pilot | deepak@demo.example.com | — | Angul audit; reported DRN-0005 gimbal |
| Meena Rao | Pilot | meena@demo.example.com | — | Licence **expired** (cannot be pilot on a check-out) |
| Kiran Behera | Pilot | kiran@demo.example.com | — | Next project, reservation approved |
| Vikram Singh | Pilot (deactivated) | — | — | Cannot sign in; history kept |
| Anita Das | Surveyor | anita@demo.example.com | — | DGPS sessions in Keonjhar |
| Rahul Mohanty | Surveyor | rahul@demo.example.com | — | Angul survey (static and RTK) |
| Fatima Khan | Surveyor | fatima@demo.example.com | — | Jajpur haul road survey |

**Desktop:** the PC must be connected to the shared database (the sign-in screen says
*shared database*); sign in as `priya` or `arjun`.

**Phones:** install the IMS Field app, sign in with the email and the demo password. For a
smooth demo use two phones: one admin (Priya) and one pilot (Ravi).

## Part 5 — What is in the data

**Projects**

| Code | Status | Story |
|---|---|---|
| PRJ-KJR-2608 | Finished (~3.5 months ago) | Ravi + Anita; 5 flights; DRN-0001 chipped a propeller (DEF-0001), fixed under WO-0001 |
| PRJ-ANG-2609 | Finished (~2.5 months ago) | Deepak + Rahul; 6 flights; BAT-0007 came back with a loose connector |
| PRJ-JSP-2610 | Finished (~5 weeks ago) | Sunil + Fatima; 5 flights, RTK survey |
| PRJ-KJR-2611 | **Active, in the field** | Ravi, Kiran, Anita; mapping kit 2 + DGPS set 2 out since 3 days; 5 flights so far (one today) |
| PRJ-TLC-2612 | Planned (in 9 days) | Kiran + Fatima; mapping kit 1 and DGPS set 1 **reserved** (approved) |
| PRJ-JSP-2612 | Planned (in 18 days) | Deepak + Rahul; reservation **waiting for approval** |

**Equipment worth scanning** (tags are on the item pages; print labels from the desktop)

| Tag | What you will see |
|---|---|
| DRN-0001 | Busy drone: 47 h, its 50 h inspection due soon; full history with 10 flights, a fixed defect, firmware |
| DRN-0002 | Usable with a limitation (deferred defect on a landing leg); insurance expiring in 18 days |
| DRN-0003 | **Cannot go out**: third-party insurance missing |
| DRN-0004 | Out on PRJ-KJR-2611 right now |
| DRN-0005 | **Grounded**, in the workshop, waiting for a gimbal motor (WO-0002) |
| BAT-0002 | Battery health trend falling from 97% to 88% over four months |
| BAT-0004 | Near its cycle limit |
| BAT-0005 | **Swollen** at its last check: grounded |
| BAT-0010 | Retired |
| GNS-0005 | **Calibration expired** |
| GNS-0006 | Calibration expires in 20 days |
| DCH-0002 | Charger reported yesterday as noisy and hot |

## Part 6 — A suggested presentation walk-through (15 minutes)

1. **Desktop, as Priya** — the Dashboard: fleet split into ready / out / maintenance /
   grounded, hours flown, risks. Then *Alerts*: the swollen battery, the grounded drone,
   expired calibration, missing insurance, Sunil's licence.
2. **Phone, as Priya** — Home (the same picture on the phone), *People* (who is in the
   field: Ravi, Kiran, Anita on PRJ-KJR-2611), open Ravi's page (hours per month chart),
   *Alerts*.
3. **Phone, as Ravi** — Home shows his month and the equipment with him. Open
   PRJ-KJR-2611: the flight timeline (today's flight). Tap **Log flight**, use the
   **flight timer** (Take off → Landed → Log flight), then **Next flight (same setup)**.
4. **Scan** (or open) **DRN-0001**: the passport, the 50 h bar, tabs Work / Care /
   History with charts. Then **DRN-0003**: "Cannot go out: insurance missing".
5. **No signal**: turn on airplane mode on Ravi's phone, report a defect on DCH-0002
   ("Saved on this phone"), turn airplane mode off: it is sent; it appears in Priya's
   Alerts.
6. **Check-out**: as Kiran, open PRJ-TLC-2612 → *Check out*: the reserved kits, the cart,
   and what happens when you add GNS-0005 (calibration expired: refused, with *Swap*).
7. **Desktop, as Arjun** — *Maintenance*: WO-0002 waiting for parts; the deferred defect on
   DRN-0002; *Equipment → Import* to show the Excel import (use
   `docs\templates\equipment-trial-data.xlsx`: 121 items).

## Part 7 — After the presentation

* To **start real use**: Part 2 again (erase), then follow `docs/GO_LIVE.md`.
* To **reset the demo** for another presentation: Part 2, then Part 3 (2 minutes).
* Anything you added during the demo (flights, defects, imported items) is erased by Part 2.

## Excel import

The Excel import (*Equipment → Import* on the desktop) works on the shared database: it was
tested with `docs\templates\equipment-trial-data.xlsx` (121 items with usage hours, UIN,
insurance and calibration papers) — all 121 imported, and importing the same file again
correctly refuses every row as "already registered", so nothing is ever doubled. The
blank template is `docs\templates\equipment-import-template.xlsx`. The trial file's tags
(DRN-0901 ...) do not clash with the demo data, so you can import it during the demo.
