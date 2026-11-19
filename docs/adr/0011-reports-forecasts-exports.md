# ADR-0011: Reports, forecasts and exports

- **Status:** Accepted
- **Date:** 2026-11-12

## Context
Management reports (pilot hours, surveyor work, project totals, GCP stock and what maintenance is coming) were built by hand in spreadsheets from V1.2.3 exports. Sprint 9 brings them into the app with a dashboard, forecasts and Excel/PDF exports. The figures must agree with the rest of the app, and forecasts must be explainable to the people acting on them.

## Decision
1. **Reports are calculated, never stored.** Each report is read from the same ledgers and records the screens use: sorties and survey sessions, the usage ledger, deployments, stock movements, bookings, battery checks and the maintenance programme. Cancelled logs are excluded. There is no reporting table to keep in step.
2. **The maths lives in the domain** (`ims.domain.reporting`) as pure functions with their own tests. The application service (`ReportService`) gathers records and checks permissions: reports need `report.view`, the GCP forecast `stock.view`, and the dashboard and predictions `asset.view`.
3. **Indian financial year** (1 April to 31 March, "FY 2026-27") for every yearly report and for the month-by-month figures.
4. **Forecasts are plain and explainable:**
   - **Usage rate** is the average use per day over the last 60 days, net of reversals. Opening balances and adjustments are not use.
   - **Due in N days** divides what is left of each maintenance interval by that rate and takes the soonest. Calendar intervals count down by themselves; a measure that is not being used never falls due.
   - **Battery health trend** is a least-squares line through measured readings (at least two days apart). It projects when the pack reaches its health limit and is shown as points per month.
   - **GCP forecast** is free stock (on hand minus booked) divided by the banners used or left on site in the last 90 days.
   - **Risk score** (0–100) is the worst of a few signals, and the reason behind it is always shown with it:
     - any grounding reason: 100
     - a maintenance task due now, or within 7, 30 or 60 days: 100, 75, 45 or 20
     - battery health heading for its limit within 60 days: 60
     - an open defect, or a battery near its cycle limit: 50
     - other battery warnings (such as storage charge due): 25
5. **Exports are written from the same tables shown on screen.** The view-model builds one `Table` list per report and passes it both to the page and to the writer, so a file never differs from the screen.
   - **Excel** (openpyxl): one sheet per table, title and period on top, frozen header, numbers stored as numbers.
   - **PDF**: Qt's own text document printed to A4 landscape, so no extra PDF library is needed.
   - Writing runs in the background; the file opens when done.
6. **Images per flight** are recorded on the flight log (migration 0008), so project reports can total them.

## Consequences
- Every report is current the moment a log is saved; there is nothing to rebuild or reconcile.
- Reports cost a fleet-wide read, which is fine at this scale. A future SharePoint or Supabase adapter can cache or pre-aggregate behind the same ports if it needs to.
- Forecasts are simple averages and will lag sudden changes in workload. The 60-day window is a named constant and can be tuned.
- openpyxl becomes a runtime dependency (pure Python, MIT-licensed).

## Alternatives considered
- **Stored monthly summaries:** faster, but a second copy of the truth that cancelled logs and late entries would make wrong.
- **Machine-learning failure prediction:** there is not enough failure history yet, and a score nobody can explain will not be trusted on site. The plain signals can be replaced later behind the same `risk` function.
- **ReportLab or a browser for PDFs:** an extra dependency or process. Qt already renders the HTML table well enough for A4.
