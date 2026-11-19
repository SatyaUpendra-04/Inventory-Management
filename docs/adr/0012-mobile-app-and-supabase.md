# ADR-0012: The phone app, Supabase, and rules as database functions

- **Status:** Accepted
- **Date:** 2026-11-19

## Context
Crews need to check equipment out and in, log flights and survey sessions, and report problems from their phones in the field. The phone and the desktop must share one set of data, and a signed-in person must not be able to get around the rules (taking a grounded drone, skipping the DGCA licence check, double-taking equipment) by talking to the database directly. Backend Plan B (Supabase, ADR-0002) is chosen.

## Decision
1. **Supabase (PostgreSQL)** holds the data, with Supabase Auth for sign-in. The tables keep the desktop's table and column names with proper PostgreSQL types, so the desktop can move onto the same database.
2. **All tables live in a private `ims` schema** that the Supabase API does not expose. Row level security is on for every table with no policies, and the client roles have no privileges.
3. **The rules are PostgreSQL functions** (the product owner chose this over a separate API server). Thirteen API functions in `public` are the only things a signed-in client can call. Each one:
   - checks the caller against `ims.users` (unknown or deactivated accounts are refused) and their role's permissions;
   - validates every input;
   - locks rows in a fixed order;
   - runs as one transaction;
   - is idempotent through a command id.

   Because a PostgreSQL function is one transaction, the desktop's saga steps (ADR-0007) are not needed here.
4. **The rules exist twice**, in Python (desktop) and in SQL (Supabase), until the desktop calls the same functions. To limit drift:
   - the SQL keeps the Python messages word for word;
   - the database tests cover each rule;
   - reference data is generated from the Python definitions, with a test that fails on drift.
5. **The phone app is Expo (React Native, TypeScript)**, Android first and online only:
   - sessions are kept in the Keystore/Keychain;
   - the app locks after 5 minutes in the background (device biometrics or PIN);
   - only the public anon key ships in the app;
   - QR codes are accepted only as IMS labels.
6. **Accounts** are created by invitation (public sign-up off) and linked to IMS people by an owner-only function (`ims.link_accounts`).

## Consequences
- A stolen session token can do no more than the person could do in the app; the database enforces every rule.
- Rule changes must be made in both places until the desktop uses the Supabase functions (backend sprint).
- The phone needs a signal; offline queuing can be added later on top of the command ids, which already make retries safe.

## Alternatives considered
- **A Python API server reusing the desktop's rules:** one copy of the rules, but a server to host and run. Not chosen.
- **Supabase Edge Functions (TypeScript):** also a second copy of the rules, plus cold starts and more moving parts than SQL functions next to the data.
- **Direct table access with RLS only:** RLS can say who may touch a row, but not express check-out readiness or ledger rules, so it would leave loopholes.
