# Provisional decisions — mobile-app (phase 1)

Status: PROVISIONAL. ACE proposed these on 2026-12-08 under the founder's rule: "proponha valores provisórios explícitos, registre-os e continue". Each one can be changed at the plan's ratification. Specialists (architecture, database, API) must follow this file. If a specialist disagrees, it records the disagreement in its own doc and does not silently diverge.

Sources: `docs/palavras-do-founder.md`, `docs/referencias/empet-backend-recon.md`, `docs/referencias/empet-mobile-recon.md`.

## D1 — Repository layout (monorepo)
```
mobile-app/
  backend/      Laravel 12 API (PHP 8.4)
  mobile/       Expo app
  docker/       Dockerfiles and the Postgres init script
  compose.yaml  local stack (never started by agents)
  docs/
```

## D2 — Report model (the one data-model interpretation the founder should check)
The founder lists the states `lost, found, sighting, resolved, cancelled` and the tables `pet_reports` and `sightings`. Interpretation:
- **`pet_reports`** is any public report placed on the map. Its `status` drives a state machine:
  - Start states, chosen by the kind of report:
    - `lost`: an owner lost their pet. `pet_id` is required and must be the reporter's own pet.
    - `found`: someone found an animal and is holding it.
    - `sighting`: someone saw an animal on the street and is not holding it.
    - `found` and `sighting` reports have no `pet_id`. They carry their own species, breed, size, sex, color, characteristics and photos.
  - Terminal states:
    - `resolved`: the animal is back with its owner, through a confirmed match or "marked as found".
    - `cancelled`: the reporter withdrew the report.
  - Allowed transitions: `lost→resolved`, `lost→cancelled`, `found→resolved`, `found→cancelled`, `sighting→resolved`, `sighting→cancelled`. Every other transition is refused with 409/422.
  - A `sighting` can be upgraded to `found` when the reporter picks the animal up. This is provisional.
  - "Marcar o pet como encontrado" means `lost → resolved` with `resolution = found_by_owner | via_match`.
  - A resolved report can be reopened to `lost` within 7 days. This is an open question, not built in phase 1.
- **`sightings`** are "I saw THIS lost pet" records attached to a specific `lost` report: a location, a time, a note and an optional photo. They feed the owner's timeline and notifications. They are not matched; matching runs only between `pet_reports`.
- **`matches`** always pair one `lost` report with one `found` or `sighting` report. There is a unique pair `(lost_report_id, candidate_report_id)`.
- **`report_characteristics`** is the characteristics snapshot of a report. For `lost` it is copied from the pet when the report is created and can be edited afterwards.

## D3 — Match states
- States are `pending → notified → confirmed | dismissed`. The transition `pending → dismissed` is also allowed.
  - `pending`: created by the worker.
  - `notified`: the owner was notified, set by the notification job.
  - `confirmed` / `dismissed`: set by the lost report's owner.
- `confirmed` resolves both reports in one transaction. The other open matches of the lost report become `dismissed`, with a `match_actions` row of actor `system`. **Nothing is ever hard-deleted.**
- Every transition writes a `match_actions` row: actor user or system, from, to, reason, and timestamp.

## D4 — Auth: Sanctum personal access tokens (Passport rejected)
- **Sanctum.** The only client is our own first-party mobile app. Sanctum tokens are opaque and hashed in the DB, with per-device names and abilities, and there is no OAuth server to run.
- **Passport rejected.** Its OAuth2 server (client credentials, auth code + PKCE, JWT signing keys) only pays off for third-party clients or SSO, which are out of scope.
- **API only.** No session or cookie auth: `statefulApi()` stays off, and there is no web guard for business routes.
- **One token per device.** The token name is the device name. Login does **not** revoke other devices; logout revokes only the current token.
- **Expiry.** `expiration` is 60 days (provisional). Unused tokens are pruned by the scheduler (`sanctum:prune-expired`).
- **Password recovery.** Reuse the old pattern: a 6-digit code, hashed, valid 15 minutes, at most 5 attempts, then a short-lived reset token. The reset revokes all tokens.
- **Rate limits.** login 10/min per email+IP; register 5/min per IP; forgot-password 3/15 min per email.

## D5 — Geography
- Every location is a `geography(Point,4326)` column, NOT NULL where the record requires one, with a GiST index. Nearby queries use `ST_DWithin`; sorting and output use `ST_Distance`. No plain lat/lng columns.
- Package: `clickbar/laravel-magellan` if it supports Laravel 12 when the backend is built. Otherwise use raw SQL behind a small `GeoPoint` value object and a query scope, as in the old project. The backend worker verifies the version live before choosing.
- The API takes and returns `{ "latitude": .., "longitude": .. }` and validates ranges.

## D6 — Matching (heuristic v1, not image recognition)
- Runs only in the worker. A `MatchReportJob(report_id, version)` is dispatched `afterCommit` when a report is created or its location or attributes change. It implements `ShouldBeUnique` per report and takes a `Cache::lock` per **pair**. Matches are written with an upsert on the unique pair, so a run can be repeated safely.
- Provisional settings in `config/matching.php`:

| Setting | Value |
|---|---|
| `radius_km` | 10 |
| `window_days` | 30 (the candidate's `occurred_at` must fall between the lost date − 3 days and the lost date + 30 days) |
| `threshold` | 45 / 100 |
| `max_open_per_report` | 20 |

- Same species is a hard filter.
- Score weights (sum 100):

| Criterion | Weight | Rule |
|---|---|---|
| distance | 25 | linear, to 0 at the radius |
| breed | 15 | 15 when equal; 8 when mixed/unknown on either side; −10 on a known mismatch |
| size | 10 | exact 10, one level off 4 |
| sex | 10 | equal 10, unknown 5, different −15 (a near-veto) |
| color | 15 | Jaccard on normalized color tokens |
| characteristics | 15 | Jaccard |
| time | 10 | linear decay across the window |

- **Quality multiplier.** The raw score is multiplied by a data-quality factor between 0.7 and 1.0, set by how many optional fields are filled on both sides. The multiplier is recorded in the result.
- **Persisted result.** Each match stores `score`, `score_breakdown jsonb` (per criterion: points, max and reason) and `explanation`, a short human-readable pt-BR text built from the breakdown, for example: "Mesma espécie e porte; cor parecida (caramelo); visto a 1,2 km, 2 dias depois".
- **Photos.** Photos are not scored in v1. A `VisualEvidenceProvider` interface exists with only a `NullProvider`. Image AI is future work, with its own plan and tests.
- **Failures.** They go to `failed_jobs` and to `matching_runs` (report_id, started_at, finished_at, candidates, created, updated, error). The command `matches:reprocess {report?}` re-runs matching safely.

## D7 — Queues, Redis and scheduler
- Redis serves the queue, the cache and the locks. Queues are named `matching`, `notifications` and `default`. Horizon is not used in phase 1 (provisional), and `queue:work` runs per queue in the worker container.
- Notifications are queued (`ShouldQueue`, `notifications` queue). There are two channels: database (in-app) and push. For push, `expo-server-sdk` is not available in PHP, so phase 1 uses a `PushSender` interface with a `LogPushSender`. The Expo push HTTP API sender is a later issue. No external service is needed for the first run.
- **Scheduler.** Timezone `America/Sao_Paulo` is set explicitly per event (`->timezone()`). The app itself stays in UTC. The scheduler only dispatches jobs:

| When | Job | What it does |
|---|---|---|
| daily 09:00 | `RemindStaleLostReportsJob` | A report lost for 7, 14 or 30 days (`config('reminders.days')`) gets one reminder per threshold. |
| hourly | `ReprocessPendingMatchesJob` | Re-runs matching for open reports updated recently and for failed runs, and dismisses pending matches older than 30 days with a `match_actions` reason of `expired`. |
| daily 03:00 | `ExpireNotificationsJob` | Deletes read notifications older than 90 days and unread ones older than 180 days. |
| daily 04:00 | `sanctum:prune-expired` | Removes expired tokens. |

## D8 — Photo storage
- One `filesystems` disk name, `photos`, driven by `PHOTOS_DISK`. Its default is `local`, on the `public` disk, so the first run needs no outside service. An `s3` config works with MinIO through `AWS_ENDPOINT` + `use_path_style_endpoint`.
- The upload request only validates the file and stores the original under a temporary path. A `ProcessPhotoJob` on the `default` queue converts the photo to JPEG, resizes it to 1600 px, strips EXIF/GPS and creates a 400 px thumbnail. It runs outside any HTTP transaction.
- Limits: 5 photos per pet or report, each at most 8 MB, in jpeg, png, webp or heic.

## D9 — API conventions
- `/api/v1`. Resources are camelCase.
- Errors use the format `{ message, errors?, code }`. Codes are stable strings such as `report.invalid_transition`.
- Lists are paginated with `per_page` in 1..50 (default 15) and a whitelisted `sort`.
- Map endpoint: `bbox` or `lat/lng/radius_km` with at most 50 km, returning at most 300 points, with no pagination.
- Idempotency on create: an `Idempotency-Key` header is optional for POST reports, a provisional choice for flaky mobile networks.

## D10 — Privacy (needs a check at ratification)
- **Approximate location in public views.** A report's public location is rounded with ~150 m jitter. This protects the owner's home address. The exact point is visible only to the owner and is used by matching.
- **No contact data in public resources.** Contact happens through the app once a match is confirmed. Phone sharing is not in phase 1.
- Uploaded photos have their EXIF/GPS data stripped.

## D11 — Mobile stack
- **Platform.** Expo SDK 55 (the version the old app runs; recheck the latest stable when the app is built), with a development build (EAS dev client) instead of Expo Go.
- **Libraries.** Expo Router (typed routes), TypeScript strict, TanStack Query, Zustand, axios, RHF + Zod, NativeWind, react-native-maps, expo-location, expo-image-picker + expo-image-manipulator, expo-image, expo-secure-store, NetInfo (`onlineManager`), and expo-notifications (registration in phase 1; real push later).
- **Tests.** jest-expo + @testing-library/react-native. Scripts: `lint`, `typecheck`, `test`, plus `expo export` as the build check.
- **Rules carried over from the old guide,** with these fixes:
  - log out only on a 401;
  - show an error as an error, never as an empty list;
  - show a visible notice when the default region is in use;
  - show an offline banner;
  - never fall back to fake data.

## D12 — Tooling limits on this machine (2026-12-08)
- This host has no `php`, `psql` or `redis-server`. Agents do not start Docker.
- Until the founder decides about PHP, backend code is written but not executed. Every backend test result is reported as **NOT VERIFIED**, with the reason. Tests never fall back to SQLite.
- PostGIS tests are written against `pgsql` and are marked NOT VERIFIED until a PostGIS database is available.
