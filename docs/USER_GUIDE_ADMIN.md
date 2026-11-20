# IMS desktop: guide for administrators

This guide is for the people who run the equipment office: registering equipment, adding
people, planning projects, keeping maintenance and papers in order. Pilots and surveyors
use the phone app; their guide is `USER_GUIDE_CREW.md`.

Words used here:

| Word | Meaning |
|---|---|
| **Item** | One piece of equipment with a tag, such as `DRN-0001` (a drone) or `BAT-0004` (a battery). |
| **Kit** | A set of items that go out together, such as a mapping kit or a DGPS set. |
| **Check-out** | Equipment leaving the store for a project (a *deployment*). |
| **Grounded** | An item that must not be used until it is fixed and signed off. |
| **Shared database** | The online database (Supabase) that the desktop and every phone use. |

---

## 1. Installing and starting

1. Run **IMS-Setup-<version>.exe** (from your IT contact or the release page). Choose
   *Create a desktop shortcut*. Windows may warn that the publisher is unknown until the
   installer is code-signed: choose *More info → Run anyway* only for an installer you
   got from your own team.
2. The first time, connect the app to the shared database (your IT contact does this once
   per PC): open *Command Prompt* and run
   `"C:\Program Files\Inventory Management\IMS.exe" connect --host <host> --project-ref <ref>`.
   Without this the app works on a file on this PC only (the sign-in screen says
   *this PC*); with it, it says *shared database*.
3. Start **Inventory Management** from the Start menu or the desktop.

## 2. Signing in

* Use your **IMS username** and your **desktop password**. The desktop password is given to
  you by the project owner (it is separate from your phone password).
* Only active administrators can sign in to the desktop. Pilots and surveyors see
  *"Only active administrators can use the desktop app"*: that is expected.
* To change your desktop password: click your name (top right) → *Change password*.
* If you forget it, ask the project owner to set a new one.

## 3. Finding your way

* The **sidebar** on the left lists the pages: Dashboard, Equipment, Kits, Stock, Projects,
  Check-outs, Reservations, Maintenance, Batteries, Reports, People, Sites, Settings, Help.
* **Ctrl+K** searches everything (items, people, projects, help).
* **F1** opens help for the page you are on.
* **Ctrl+Shift+L** switches between light and dark.
* Lists fill in a few seconds after signing in on the shared database: that is normal.

## 4. Everyday tasks

### Add a person
*People → Add person.* Fill in name, username, employee ID, role, work email and phone.
Pilots also need their **DGCA Remote Pilot Certificate** number and expiry.
When you save, the app shows a **temporary password**: give it to the person. On the
shared database they can sign in to the **phone app** straight away with their work email
and that password, and change it under *Me*.

### Reset someone's phone password
*People →* open the person *→ Reset password.* Give them the new temporary password.

### Deactivate someone who left
*People →* open the person *→ Deactivate.* They can no longer sign in anywhere. Their
history stays.

### Register equipment
*Equipment → Register.* Choose the kind of item, give the serial number, make and model.
The tag (`DRN-0005`) is given automatically. Print its QR label from the item page.
Many items at once: *Equipment → Import* with the Excel template.

### Build a kit
*Kits → New kit.* Choose the template (drone kit, DGPS set); the checklist shows what is
still missing. *Add a spare* for extra batteries.

### Plan a project and check equipment out
1. *Projects → New project*: code, site, dates, chief pilot, lead surveyor.
2. *Check out*: pick kits or items from the shop tiles, add the crew. The cart shows
   problems (grounded, papers missing, booked elsewhere) and offers *Swap*.
3. *Check out* when the cart is ready. Crews can also check out from the phone.

### Return equipment
*Check-outs →* the deployment *→ Return.* Record the condition of each item; anything
damaged becomes a defect.

### Maintenance and defects
* *Maintenance* lists what is due and overdue. Items past a limit are grounded
  automatically.
* Defects reported from the phone appear on the *Alerts* list and the item page. Assess
  each one: *defer* (with a limitation and a date) or *open a work order*.
* A work order is closed and **signed off** by an administrator; the item is then usable.

### Batteries
*Batteries* shows cycles, health and storage reminders. Swollen or damaged packs are
grounded. Record checks on the phone or here.

### Papers
Each drone needs its **UIN** and **third-party insurance**; receivers need a
**calibration certificate**. Add them on the item page (*Papers*). Expiring papers appear
in Alerts 30 days ahead.

## 5. Reports and the dashboard

*Dashboard* shows the fleet (ready, out, in maintenance, grounded), flying hours and risks.
*Reports* has pilot hours, surveyor hours, project summaries and the GCP banner forecast;
each can be exported to Excel.

## 6. Backups

*Settings → Data → Back up now* saves a full copy of the shared database (and all pictures
and certificates) on this PC, in a dated folder. Do it **weekly** and before big changes.
The copy opens offline with your desktop password (ask IT to start the app with the
backup folder). Restoring a backup into the shared database is done by IT
(see the developer guide).

## 7. Updates

*Settings → About* says whether a newer version is available, with a *Download* button.
Install it over the old one; your data and settings are kept.

## 8. When something goes wrong

| What you see | What to do |
|---|---|
| "The username or password is not correct." | Check the username and desktop password. Ask the owner to reset it. |
| "Only active administrators can use the desktop app." | Your account is not an active administrator. Ask the owner. |
| "Cannot reach the IMS database." | Check the internet connection, then try again. |
| The sign-in screen says *this PC* instead of *shared database* | The PC is not connected to the shared database: ask IT to run `IMS.exe connect …` (section 1). |
| A button stays greyed out | Wait a few seconds; if it lasts, close and reopen the app. |
| "Something went wrong. The details are in the log file." | Note what you did and send the log file `%LOCALAPPDATA%\IMS\Logs\ims.log` to IT. |
