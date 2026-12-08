# Reference recon: empet-mobile (read-only)

Source: `/Volumes/trabalho/projetos/empet-mobile`, branch `main` @ `0f765f0` (67 commits, 2026-03-24 → 2026-04-06). Read 2026-12-08 by a read-only explorer agent. Nothing was modified and no npm, expo or tsc command was run. Paths below are relative to that repo.

## Summary
The biggest gaps are:
- **Offline boot logs the user out.** Any failure while the session is restored (`stores/auth.ts` `hydrate()` → `clearAuth()`) signs the user out, a network failure included.
- **An error looks like "nothing nearby".** On the home map, the list and the sightings screen, an API error renders as the empty state.
- **No tests at all.** There is no test library and no test file.
- **No push.** `expo-notifications` is not installed. The in-app list polls every 30 s.

None of these is a reason to drop Expo.

## Stack (package.json, installed versions checked in node_modules)

| Area | Libraries |
|---|---|
| Core | expo ~55.0.9 (SDK 55) · react-native 0.83.4 · react 19.2.0 |
| Navigation | expo-router ~55.0.8 with typed routes |
| Styling | nativewind ^4.2.3 · tailwindcss ^3.4.19 |
| Data | @tanstack/react-query ^5.95.2 · zustand ^5.0.12 · axios ^1.13.6 |
| Forms | react-hook-form ^7.72.0 · zod ^4.3.6 |
| Map, location, media | react-native-maps ^1.27.2 (no Mapbox) · expo-location ~55.1.4 · expo-image-picker ~55.0.14 · expo-image-manipulator ~55.0.11 · expo-secure-store ~55.0.9 |
| UI | reanimated 4.2.1 · gesture-handler ~2.30 · @gorhom/bottom-sheet ^5.2.8 · date-fns ^4.1.0 |
| Dev | typescript ~5.9.2 · eslint ^9 + eslint-config-expo · prettier |

Not installed:
- expo-notifications
- expo-device
- expo-image (the plain RN `Image` is used)
- NetInfo
- jest, jest-expo, @testing-library/react-native

## Screens vs the new spec

| New spec screen | Status | Where |
|---|---|---|
| Welcome, login, register | exists | `src/app/(auth)/welcome, login, register` |
| Access recovery | exists | 3 steps: email → OTP → new password |
| Home with map and list | exists | `(tabs)/index.tsx` with a toggle; the list is a 2-column infinite scroll |
| Filters | partial | species and size only; no radius, date or status filter |
| My pets | exists | `(tabs)/pets.tsx`, `(pets)/[id]` |
| Create and edit pet, with photos | exists | `PetForm`, `PhotoUploader` (gallery only, no camera) |
| Report lost | exists | `(reports)/lost/[petId]`, update, success |
| Report found or sighting | exists | `(sightings)/new.tsx` (free sighting with photos), `(reports)/sighting/new.tsx` |
| Report detail with matches and actions | partial | the owner's actions are on the pet detail page; matches are in `(matches)/...` with Pending, Confirmed and Dismissed tabs, confirm/dismiss and an AI badge |
| Notifications | partial | in-app list with mark-read; no push and no deep links |
| Settings | exists | menu: phones, change password, notification settings, my lost pets, my sightings |

## API client (`src/services/api/client.ts`)
- `EXPO_PUBLIC_API_URL`, which includes `/api/v1`. Timeout 15 s.
- The Bearer token comes from a Zustand store and is persisted in SecureStore (`auth_token`).
- A 401 response calls `clearAuth()`. Nothing handles 429 or 5xx.
- 422 errors are mapped onto form fields by `utils/map-api-errors.ts`.
- `ResourceResponse` and `PaginatedResponse` envelopes, with snake_case `meta`.
- QueryClient uses its defaults. There is no offline handling, no NetInfo and no persisted cache.
- There is **no mock data** when the API fails. But:
  - an error is shown as an empty result (home, sightings, matches);
  - the location falls back to `DEFAULT_LOCATION` (Campo Grande, MS) without telling the user that the area shown is not theirs.

## Location, map and images
- **Location:** foreground permission, `Accuracy.Balanced`. When the permission is denied, a modal opens once per session.
- **Map:** react-native-maps (Apple Maps on iOS, Google on Android). Region changes are debounced 500 ms, and the radius is derived from the zoom, clamped to 1–100 km.
  - Map and list use separate endpoints: `/pet-reports/lost/map` and the paginated `/pet-reports/lost`.
  - `tracksViewChanges` is on, and `MarkerCluster` exists but is unused.
- **Images:** up to 2 MB each in jpeg, png, webp or heic. HEIC is converted to JPEG, images are resized to 1600 px and EXIF rotation is fixed. Uploads are multipart, with `new_photos[]` and `delete_photo_ids[]`.
- **Config gaps (app.config.ts):**
  - no permission plugins or permission strings;
  - no Google Maps key;
  - a broken adaptive-icon path;
  - no eas.json.

## Tooling
- Scripts are start, android, ios, web, lint and format. There is no `test` script and no `typecheck` script (`tsc --noEmit` appears only in the docs). There is no CI.
- TypeScript is strict with 0 `any`. There are 23 `as never` route casts.
- 43 files use `style={{}}` or `StyleSheet` against the "NativeWind only" rule.

## expo-frontend-guide.md: rules kept for the new project
1. TypeScript strict, no `any`.
2. Function components only.
3. NativeWind for styling.
4. Expo Router for navigation.
5. Every API call goes through TanStack Query.
6. Forms use RHF + Zod, with schemas mirroring the backend rules.
7. Zustand only for global state.
8. Labels from enum maps.
9. Handle 200, 201, 401, 403, 422, 429 and 500.
10. Every action has a loading state and every list has an empty state.
11. An offline banner "Sem conexão".
12. pt-BR UI.
13. No UI kits.
14. `useInfiniteQuery` with `per_page` = 15.
15. Photos: at most 5, 2 MB each.
16. Dates arrive from the API in ISO UTC and are shown in pt-BR.

The team's CLAUDE.md adds:
- the feature recipe: types → query-keys → api module → hook → schema → screen;
- toasts for general errors and inline messages for field errors;
- `BottomSheetModal` for modals.

## Reuse vs avoid

**Reuse:**
- the layering (api objects, a hook per domain, central query keys, Zod per feature);
- `mapApiErrors`;
- the auth store with a `useSegments` guard;
- the photo pipeline;
- the multipart builder for Laravel;
- separate map and list endpoints;
- the fixed-center-pin location picker;
- `notification-route.ts`.

**Avoid:**
- logout on any hydrate error (clear auth only on a 401);
- an error shown as an empty state;
- a silent default location;
- no offline handling;
- no tests;
- no clustering;
- plain `Image`;
- missing permission strings;
- the `as never` casts;
- reliance on Expo Go. `docs/sdk54-downgrade.md` shows a planned downgrade because Expo Go lagged behind SDK 55.

## Recommendation (explorer)
Keep Expo (managed workflow) with **development builds (EAS)** instead of Expo Go. The whole feature set ran on SDK 55 without ejecting. Push goes through expo-notifications with config plugins. Add jest-expo + RNTL, NetInfo + `onlineManager`, and expo-image from day one.
