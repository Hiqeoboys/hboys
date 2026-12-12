---
name: backend-api-testing
description: Automated integration, contract, concurrency, and database query testing for Node.js Fastify, PostgreSQL/PostGIS, and Redis backends without touching production.
---

# Backend API & Database QA Skill

Use this skill to autonomously test Fastify endpoints, PostgreSQL/PostGIS migrations, Redis cache invalidation, auth flows, and business-rule quotas.

## Hard Guardrails
1. **Never target production** (`api.hiqeo.com` or EC2 prod DB). Use `fastify.inject()`, Vitest/Jest, or an isolated local Docker test Postgres/Redis instance.
2. **Never log secrets** from `.env` or dump real user PII in test outputs.
3. **Lock every bug with a failing test first**, then fix and re-run until green.

## Test Execution Checklist
1. **Typecheck & Build:** Run `npm run build` or `npx tsc --noEmit` inside `backend/`.
2. **Auth & Token Lifecycle:** Test expired JWT access tokens (401), refresh token rotation, revoked token rejection, and OAuth/identity validation.
3. **Leaderboard & Plan Eligibility:** Test SQL/RPC ranking queries across all categories (mountains, distance, elevation) verifying `student_annual`, annual, and `lifetime`/`ultima` (with `plus_expires_at IS NULL`) are included while `free` and `starter` are excluded. Verify Redis cache invalidation immediately after an offline session syncs.
4. **Offline Sync Idempotency:** Submit the same offline session payload twice and out-of-order timestamps; assert no duplicate rows, no 500 errors, and accurate leaderboard updates.
5. **Quotas & Race Conditions:** Fire 5 concurrent Strava import requests from a `free` user with 2 existing imports; assert strict server-side enforcement at max 3 imports (no race-condition bypass).
6. **Upload & Parser Hardening:** Feed malformed/empty/oversized `.gpx`, `.tcx`, `.fit` payloads and XML entity expansion (XXE) payloads; assert clean 400 rejection without crash or memory spike.

## Output Format
Report build/test pass counts, table of defects (`ID | Severity | Endpoint/Query | File:Line | Root Cause | Status`), and list of added test cases.
