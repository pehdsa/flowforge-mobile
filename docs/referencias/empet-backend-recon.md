# Reference recon: empet-backend (read-only)

Source: `/Volumes/trabalho/projetos/empet-backend`, branch `develop` @ `997f453` (98 commits, last on 2026-04-06). Read on 2026-12-08 by a read-only explorer agent. Nothing was modified and no composer, artisan or docker command was run.

## Stack
- PHP 8.4 (Docker), laravel/framework **v12.54.1**, laravel/sanctum **v4.3.1**, phpunit 11.5.55, intervention/image 4.0.0, league/flysystem-aws-s3-v3 3.32.0.
- Not installed: Passport, Horizon, Telescope, Pulse, Octane, any PostGIS package.
- PostGIS is used through **raw SQL**: `GEOGRAPHY(POINT,4326)` columns with GiST indexes, queried with `ST_DWithin`, `ST_Distance` and `ST_MakePoint`. Coordinates come back through a `scopeWithCoordinates()` scope (`ST_Y`/`ST_X`).
- Redis (phpredis) runs in compose, but the config defaults are still `database`. Tests run with `QUEUE_CONNECTION=sync`.
- Photos go to an S3 disk on MinIO, path-style.
- There is a web UI, against the "API-only" note in CLAUDE.md: an Inertia v3 + React admin under `/admin` with session auth, and a Blade landing page.
- Push goes through OneSignal. Optional AI uses the OpenAI vision API (`gpt-4o`).

## Tables vs the new spec

| New spec table | Old status |
|---|---|
| users | exists (role enum, softDeletes) |
| pets | exists (species DOG/CAT, size S/M/L, sex M/F/UNKNOWN, breed + secondary breed, free-text color) |
| breeds | exists (name, species, unique) |
| pet_characteristics | exists (pivot + `characteristics` catalog with category) |
| pet_photos | exists (path, position) |
| pet_reports | partial: LOST/FOUND/CANCELLED only; `location` **nullable**; no status index; "one active per pet" only in a FormRequest (race) |
| report_characteristics | **missing** |
| sightings | partial, split in two tables (`pet_report_sightings` = "saw this lost pet"; `pet_sightings` = independent stray) |
| matches | partial: `pet_matches` (report × sighting) with base/final score, AI columns, unique pair |
| match_actions | **missing**: no audit; dismissed and pending matches are **hard-deleted** |
| notifications | exists (Laravel database notifications + `user_devices`) |
| user_notification_settings | exists (flags, radius, geography location) |

## State machines
- Report: LOST → FOUND | CANCELLED. Match: PENDING → CONFIRMED | DISMISSED. There is no NOTIFIED, RESOLVED or SIGHTING state.
- Transitions are imperative `abort(422)` checks in Actions, duplicated in Policies. There is no state class and no CHECK constraint.

## Matching
- Runs in jobs dispatched `afterCommit`. Each job takes a Redis `Cache::lock` per entity with a 60 s TTL, 3 tries and backoff [10, 60]. A DB unique key protects the (report, sighting) pair. Because the locks are per entity, two jobs can race on the same pair; there is no upsert, so the loser hits the unique violation and the job is retried.
- Candidate filter: same species, another owner, `ST_DWithin` 25 km.
- The score has a maximum of 95 and can go negative:

| Criterion | Points |
|---|---|
| Proximity | 35·(1−d/25000) |
| Breed | +25 / +12 / +5 / 0 / −15 |
| Size | 10 / 4 / 0 |
| Sex | 10 / 5 / −10 |
| Color | Jaccard ×5 |
| Characteristics | Jaccard ×10 |

- A match is created at 30 points or more, with at most 20 pending per report.
- The per-criterion breakdown is **computed and thrown away**. The only "explanation" is the AI summary.
- Optional AI adjustment: final score = base ± 10, gated by confidence.
  - **Bug:** a re-score overwrites `final_score` with the base score and keeps `ai_status=SUCCESS`.

## Queues and schedule
- Jobs: NotifyNearbyUsersOfLostPet, ProcessReportSightingMatching, ProcessSightingMatching, ProcessMatchAiEvaluation. All run on the `default` queue.
- **Notifications are not queued.** OneSignal is called synchronously inside HTTP requests.
- **No scheduled task exists.** The scheduler container runs `schedule:work` with nothing to do. The timezone is UTC.

## Auth
- Sanctum personal access tokens. Login **revokes every token**, so only one device can be signed in. Tokens never expire.
- Password reset uses a 6-digit code: hashed, 15 min, at most 5 attempts, then a reset token. Rate limiters: register 5/min, login 10/min.
- The admin panel uses web session auth, and `statefulApi()` is enabled.

## Photos
- Intervention converts images to JPG. JPEGs are not resized and their EXIF/GPS data is **not** stripped.
- Conversion and the S3 upload run **inside the HTTP request and the DB transaction**, so a rollback leaves orphan objects.
- Limits: 5 photos per pet, 3 per sighting, 5 MB each.

## API
- `/api/v1`, with thin controllers calling Actions, DTOs and FormRequests. Resources are camelCase and expose location as `{latitude, longitude}`. Errors use the default Laravel shape.
- Pagination: `per_page` has **no upper bound**, and `sort` accepts any column name, so an unknown column raises a SQL error.
- The pet-sightings index has no radius limit.

## Docker
- Services: postgis/postgis:16-3.4-alpine (amd64 forced), redis:7, backend (`artisan serve`), worker, scheduler, minio.
- The network is external and must be created by hand. Environment variables are copy-pasted across the app services.
- Migrations run on every boot. Production still uses `artisan serve`.

## Tests
- 38 files and 470 tests, all PHPUnit, against **real PostGIS** (`DB_CONNECTION=pgsql`, `empet_test_db`).
- Unit tests cover scoring and the AI layer.
- Gaps:
  - no end-to-end test of the matching jobs: creation, dedup, the cap and re-score;
  - no concurrency test;
  - the admin panel is untested.
- The cached last run (`.phpunit.result.cache`) shows about 414 defects, probably because the database was unreachable. Nothing was re-run.

## Reuse vs avoid
**Reuse:**
- geography + GiST + ST_DWithin/ST_Distance with a coordinates scope;
- jobs dispatched afterCommit, with locks and a unique pair;
- the base/final score split with a pluggable provider (kept as a future extension, not in v1);
- penalties for a known mismatch;
- Actions, DTOs, FormRequests, Policies and camelCase Resources;
- the hashed reset code with an attempt cap;
- tests against real PostGIS;
- the chunked radius notification job.

**Avoid:**
- image work inside the request and the transaction;
- synchronous notifications;
- hard deletes of matches with no audit trail;
- the AI-adjustment bug;
- nullable locations;
- "one active report per pet" without a partial unique index;
- a discarded score breakdown;
- unbounded `per_page` and free `sort`;
- revoking every token at login and tokens that never expire;
- two overlapping sighting tables;
- an empty scheduler;
- migrations run at boot;
- `artisan serve` in production;
- doc drift.
