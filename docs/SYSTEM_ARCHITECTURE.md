# SUGID — System Architecture (Verified)

> Last verified against source: 2026-12-10 (post-`d5cc4f9`).
> Only facts confirmed in source are listed. Planned or intended features belong in `DEVELOPMENT_STATUS.md`.
> Historical design docs in `docs/archive/architecture/` are **not** authoritative.

## 1. Stack

| Layer | Technology |
|---|---|
| Client | Flutter 3.47.7 (Dart SDK `^3.13.5`), Provider state management |
| Targets | Web (staff portal by default) and Android (citizen entry by default) |
| Backend | Firebase Auth, Cloud Firestore, Cloud Storage (project `sugid-5f349`) |
| Maps | `mapbox_maps_flutter`, `geolocator` |
| Photos | `image_picker`, `image` (client-side optimization in `photo_optimization_service.dart`) |
| Side server | `serve.js` (Node) — static server + UniSMS OTP endpoint. **Not called by the Flutter client** (no references found in `lib/`). |
| Server code | None. There is no `functions/` directory and no Cloud Functions. |

## 2. Code layout (`lib/`)

| Folder | Contents |
|---|---|
| `config/` | `constants.dart` (categories, statuses, priorities, barangays, hotlines, Mapbox/Firebase config), `theme.dart` |
| `models/` | `incident_model.dart`, `user_model.dart`, `advisory_model.dart` |
| `providers/` | `AuthProvider`, `IncidentProvider`, `AdvisoryProvider` |
| `services/` | Firebase citizen/staff auth, incident repository, units repository, storage, emulator config, photo optimization, JS bridge (web), legacy `incident_service.dart` / `advisory_service.dart` / `auth_service.dart` (demo/local) |
| `screens/` | `admin/`, `agency/`, `auth/`, `citizen/`, `dispatcher/`, `home/`, `report/`, `portal_landing_screen.dart` |
| `widgets/` | Nav bars (`AdminNavBar`, `AppNavBar`, `DispatcherNavBar`), map picker, live map, status badge, skeleton loader (`skeleton_loader.dart`), sync banner, unused `swipe_to_call.dart` |

Large files (refactor candidates): `dispatcher_dashboard.dart` (~219 KB), `home_screen.dart` (~76 KB), `report_screen.dart` (~55 KB).

## 3. Startup (`lib/main.dart`)

1. Mapbox token set, `Firebase.initializeApp` via `FirebaseEmulatorConfig.resolveInitOptions()` (native `Firebase.initializeApp()` using Android `google-services.json` on Android production; explicit Web options on Web; explicit `demo-sugid` options when `--dart-define=SUGID_USE_FIREBASE_EMULATORS=true`), then `FirebaseEmulatorConfig.connect()`.
2. Web Auth persistence `LOCAL`; Firestore offline persistence enabled (multi-tab on web).
3. Providers: `AuthProvider` → `IncidentProvider` (proxy, receives current user) → `FirebaseUnitsRepository` → `AdvisoryProvider`.

## 4. Routing and client guards

| Route | Guard |
|---|---|
| `/` | Auth restoring → `_AuthRestorationLoadingScreen`; transient error → `_AuthRestorationErrorScreen`; signed in → role home; else web → `PortalLandingScreen`, mobile → `CitizenEntryScreen` |
| `/emergency` | Public (`EmergencyResourcesScreen`, hotlines and safety steps without sign-in) |
| `/citizen`, `/incident-detail` | `_citizenPublicRoute` (blocks during restoration; allows unauthenticated or active citizen) |
| `/report`, `/profile` | `_citizenProtectedRoute` (requires active citizen; otherwise redirects to `CitizenEntryScreen`) |
| `/login`, `/portal/login`, `/citizen/login`, `/citizen/signup`, `/citizen/reset`, `/citizen/account` | `_authEntryRoute` (blocks during restoration; redirects signed-in users to role home; `LoginScreen` has no role picker and includes a `Back` portal link) |
| `/dispatcher/dashboard` | `_staffRoute` (`dispatcher` or `admin`, active) |
| `/admin/dashboard` | `_staffRoute` (`admin`, active) |
| `/agency/dashboard` | `_staffRoute` (`agency`, active — BUG-006 fixed) |

Client guards are UX only; Firestore/Storage rules are the authorization boundary.

## 5. Authentication

| Actor | Mechanism | Role source |
|---|---|---|
| Staff (dispatcher/admin/agency) | Firebase Auth | **Custom claims** `role`, `isActive`, `agency` (agency only, canonical 6 names from `dispatcher_dashboard.dart`). Managed administratively via `scripts/staff_claims_cli.cjs` (`npm run staff:claims`, Firebase Admin SDK; never callable by clients). |
| Citizen | Registration (Stage A): Firebase Phone Auth (`signInWithPhoneNumber` Web / `verifyPhoneNumber` Android) + `linkWithCredential` (`639XXXXXXXXX@auth.sugid.ph`). Login (Stage B): normalized phone + password via `639XXXXXXXXX@auth.sugid.ph` with controlled fallback to legacy `citizen.<digits>@login.sugid.invalid` (`user-not-found` / `invalid-credential`). Recovery (Stage C): Firebase Phone Auth OTP → active citizen profile check → `updatePassword()` on the same UID (`Pinput` OTP UI). | Firestore `users/{uid}` with `role == 'citizen'`, `isActive == true`. **No custom claims.** |
| Demo | Local `AuthService` session | Not Firebase; must never authorize backend access. |

Legacy client-side `phone_verifications` OTP and unused citizen email password reset were retired in Stage C (`match /phone_verifications/{phoneNumber}` is locked to `allow read, write: if false`).

**Staff claims & token revocation note:** Updating staff claims via `scripts/staff_claims_cli.cjs` requires the staff member to sign out and sign back in (or refresh/reload their session, triggering `getIdTokenResult(true)`) to receive the new claims in their ID token. Running `deactivate`, `revoke`, or `set --active false` revokes Firebase refresh tokens (`revokeRefreshTokens`), which blocks future token minting, but already-issued Firebase ID tokens may remain valid until they expire (up to approximately 1 hour) or the client refreshes its session.

## 6. Firestore data and rules (`firestore.rules`)

| Collection | Read | Write |
|---|---|---|
| `incidents` | Citizen: own; dispatcher/admin: all; agency: assigned to its `agency` claim | Citizen create (requires non-empty `photoUrl`); dispatcher/agency updates via validated transitions with history |
| `users` | Owner or admin (`get`); admin (`list`) | Owner create (7-field citizen profile bound to `request.auth.token.phone_number`, non-empty `fullName`/`barangay`, `role == 'citizen'`); owner update of profile fields only; no delete |
| `advisories` | Public | Admin |
| `phone_verifications` | Denied (`false`) | Denied (`false` — retired in Stage C; Admin SDK only for cleanup) |
| `units` | Dispatcher, admin, agency | Dispatcher/admin; admin delete |
| `call_logs` | Dispatcher, admin | `(isDispatcher() || isAdmin())` create with 10-field allowlist + `createdAt == request.time`; admin update/delete |

Status constants (case-sensitive): `Pending`, `Verified`, `Dispatched`, `Acknowledged`, `InProgress`, `Resolved`, `Rejected`.
Enforced transitions: `Pending → Verified | Rejected` and `Verified → Dispatched` (dispatcher/admin, with agency); then `Dispatched → Acknowledged → InProgress → Resolved` by the assigned agency (resolution notes required).

Citizen checks (`isCitizen()`) read the `users` document. Staff checks use token claims, and `isActive` must be `true`.

## 7. Storage (`storage.rules`)

Path: `incident_photos/{incidentId}/{reporterUid}_{timestamp}.jpg`. Images only, under 5 MB.

| Actor | Access |
|---|---|
| Citizen | `create` and `delete` draft-only (`!incidentExists(incidentId)`, no overwrites); `read` owner-scoped (`isDraftOrOwnIncident`); all gated by `isActiveCitizen()` (`/users/{uid}`) and UID prefix. |
| Dispatcher/admin | Read/write any incident photo (`isActive == true`) |
| Agency | Read/write only when `firestore.get(incident).assignedAgency == agency` claim. Agency isolation **is enforced** (verified by emulator tests). |

## 8. Incident submission flow

`ReportScreen` (6-step workflow including Review stage + `DraftPhotoLifecycle` cleanup) → `FirebaseStorageService.uploadPhotoBytes` (mandatory photo under `incident_photos/{incidentId}/{uid}_{timestamp}.{ext}`) → `IncidentProvider` (deletes draft photo only on confirmed rejection codes) → `FirebaseIncidentRepository.submitIncident` (create-first `reference.set(data)` with separate `incidentTime` timestamp, followed by `get(Source.server)` confirmation and idempotent retry recovery on duplicate `permission-denied` — NEW-001 fixed). `watchIncidents` marks `isServerConfirmed = false` while `hasPendingWrites` (local metadata, never written).

## 9. Local development

See `docs/firebase-emulator-development.md`. Emulators use the `demo-sugid` project: Auth 9099, Firestore 8080, Storage 9199, UI 4000. Security rules tests (`test/security/firestore.security.test.cjs` and `test/security/storage.security.test.cjs`) load `firestore.rules` and `storage.rules` via portable relative paths (`path.resolve(__dirname, '../../...')`).
