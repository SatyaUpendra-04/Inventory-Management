# User acceptance testing (UAT) plan

UAT is the trial with the real pilots, surveyors and administrators before go-live. Its
question is not "does the code work" (the automated tests answer that) but "can our people
do their real work with it, without help, in the field".

## 1. Who and when

| Role | People | Device |
|---|---|---|
| Administrator | 1-2 office staff | Desktop (installer 0.9.0) |
| Pilot | 2-3 pilots, including one with little phone experience | Their own Android phone (10+) |
| Surveyor | 1-2 surveyors | Their own Android phone |
| Observer | 1 person who writes things down and does **not** help | Paper or a shared sheet |

Duration: **two weeks**, covering at least one real (or realistic) project end to end,
including at least one day at a site with poor or no signal.

## 2. Before it starts

- [ ] Supabase: all migrations run (1-12), test data removed (`poc_remove_all_data.sql`),
      then the real sites, people and a first batch of real equipment entered (Excel import).
- [ ] Each administrator: desktop installed, `IMS.exe connect …` done, desktop login given
      by the owner (`ims.add_desktop_login`), signed in once.
- [ ] Each crew member: added under People (gives the temporary password), phone app
      installed (release APK), signed in, password changed, fingerprint lock works.
- [ ] Labels printed and stuck on the trial equipment.
- [ ] A backup made (*Settings → Data → Back up now*) before day 1.

## 3. Scenarios to run

Each scenario: the person does it **alone**, the observer notes time taken, mistakes,
questions asked, and anything that felt slow or confusing.

| # | Who | Scenario | Pass when |
|---|---|---|---|
| 1 | Admin | Add a new pilot with licence; they sign in on the phone | Pilot signs in within 5 minutes, no help |
| 2 | Admin | Register 10 items by Excel import; print labels | All 10 appear with correct tags |
| 3 | Admin | Build a mapping kit and a DGPS set | Checklists complete |
| 4 | Admin | Create a project with chief pilot and surveyor | Project visible on both phones |
| 5 | Pilot | Check out a kit for the project from the phone | Done in under 3 minutes; problems understood |
| 6 | Pilot | Fly 3 flights with the timer, "Next flight" between them | F-01..F-03 with correct times and site |
| 7 | Pilot | Log a flight with **no signal** (airplane mode), then reconnect | "Saved on this phone", later sent; appears on desktop |
| 8 | Surveyor | Log an RTK session | Hours and area correct on desktop |
| 9 | Pilot | Report a defect marked unsafe | Item grounded at once on desktop and phone |
| 10 | Admin | Assess the defect, work order, sign off | Item usable again |
| 11 | Pilot | Battery check with swelling | Battery grounded, shows in Alerts |
| 12 | Pilot | Return the kit with one item "limited" | Store custody correct; alert shown |
| 13 | Admin | Dashboard, reports, export pilot hours to Excel | Numbers match the logs |
| 14 | Admin | Back up; open the backup offline | Data and pictures visible offline |
| 15 | Any | Scan every label on the trial equipment | Each opens the right item |

## 4. Recording problems

Use one shared sheet with these columns:

| Date | Who | Scenario | What happened | What they expected | Severity | Screenshot |
|---|---|---|---|---|---|---|

Severity:
* **Blocker** — work cannot be done or data is wrong. Must be fixed before go-live.
* **Major** — work is possible but slow, confusing or needs help. Fix before go-live if possible.
* **Minor** — wording, layout, nice-to-have. Fix after go-live.

Send the sheet (and the desktop log `%LOCALAPPDATA%\IMS\Logs\ims.log` for errors) to the
developer weekly.

## 5. Exit criteria (ready for go-live)

- [ ] All 15 scenarios passed by the people who will use the system.
- [ ] No open blockers; majors fixed or accepted in writing by the product owner.
- [ ] Every crew member has done scenario 7 (no signal) at least once.
- [ ] A backup was restored once into a spare Supabase project (see the developer guide).
- [ ] The product owner signs off.

Then follow `GO_LIVE.md`.
