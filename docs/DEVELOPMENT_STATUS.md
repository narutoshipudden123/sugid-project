# SUGID — Development Status

> Last updated: 2026-12-10. Verification levels: Implemented → Static analysis → Unit/widget → Emulator → Device/browser → Production.
> "Implemented" means the code exists; it does not mean the feature works end to end.

## 1. Feature status

| Area | Feature | Status | Highest verified level | Notes |
|---|---|---|---|---|
| Citizen | Phone + password sign-up (Stage A) | Implemented | Unit/widget (`51/51`) + Emulator (`91/91`) | Phone Auth (Web+Android) + `linkWithCredential` (`@auth.sugid.ph`); device SMS still pending Phase 5 |
| Citizen | Phone + password sign-in (Stage B) | Implemented | Unit/widget (`65/65`, Stage B `14/14`) | Normalized phone → `@auth.sugid.ph` + controlled `@login.sugid.invalid` fallback, strict claim/phone/profile validation, `ProfileScreen` empty-email fix |
| Citizen | Phone OTP verification (registration & recovery) | Replaced with Firebase Phone Auth (`Pinput 6.0.2` UI) | Unit/widget (`71/71`) + Emulator (`94/94`) | `phone_verifications` retired and locked (`allow read, write: if false`) |
| Citizen | Password reset (phone OTP, Stage C) | Implemented | Unit/widget (`71/71`) + Emulator (`94/94`) | Firebase Phone Auth OTP → `updatePassword()` on existing UID; unused citizen email reset removed (`DEC-010`) |
| Citizen | Incident report with location, Review step, `incidentTime`, and mandatory photo | Implemented | Unit/widget (`report_screen_test.dart`, `incident_time_integrity_test.dart`, `firebase_incident_repository_test.dart`, `draft_photo_cleanup_test.dart`) + Emulator (`firestore.security.test.cjs` 122, `storage.security.test.cjs` 40) | NEW-001 create-first + idempotent retry recovery; 6-step flow with Review stage; separate `incidentTime` field; byte-based Web/Android upload (`BUG-011`) |
| Citizen | Incident detail / status tracking | Implemented | Unit/widget (`incident_detail_screen_test.dart`: 4 cases) | Lifecycle stepper includes `Acknowledged` and dedicated `Rejected` banner; evidence photo skeleton loader |
| Citizen | Notifications screen | Implemented | Static analysis | Shimmer skeleton loader (`NotificationSkeletonList`) while live updates load |
| Citizen | Emergency resources / hotlines | Implemented | Unit/widget (`android_manifest_test.dart`: 5 cases) | Public `/emergency` route accessible without sign-in; device dialer test pending physical Android smoke test |
| Citizen | Profile | Implemented | Unit/widget (`citizen_profile_test.dart`: 7 cases) | Editable `fullName`, `barangay`, and emergency contact wired to Firestore `users/{uid}` update rules; skeleton loader for submissions |
| Dispatcher | Incident queue, live map, verify/reject/dispatch, analytics | Implemented | Unit/widget (`dispatcher_status_test.dart`: 11 cases) + Emulator (rules) | Distinct `Acknowledged` vs `Rejected` handling; responsive Analytics workspace with skeleton loaders; Log Call safely disabled while telephony is disconnected |
| Dispatcher | Units and call logs (Firestore sync, CSV export) | Implemented | Unit/widget (`firebase_units_repository_test.dart`: 5 cases) + Emulator (`firestore.security.test.cjs`) | `call_logs` create precedence fix (`BUG-009`) + `units`/`call_logs` emulator suites |
| Agency | Acknowledge / progress / resolve assigned incidents | Implemented | Unit/widget (`agency_dashboard_test.dart`: 8 cases, `auth_provider_restoration_test.dart`: 39 cases) + Emulator (rules) | Shows photo, reporter, priority, unit, and `statusHistory`; `/agency/dashboard` guarded by `_staffRoute(context, 'agency', ...)`; strict `AppConstants.canonicalAgencies` enforcement (`BUG-010`) |
| Admin | Admin dashboard | Implemented | Unit/widget (`admin_dashboard_test.dart`) + Unit (`17/17` CLI) + Emulator (`8/8` Auth Emulator) | Fabricated `_staffMembers` list removed; Personnel tab displays real signed-in admin (`AuthProvider.currentUser`) and honest Firebase Auth / `npm run staff:claims` management notice; responsive navbar & Analytics layout |
| Admin | Advisories | Implemented (in-memory service; Firestore rules ready) | Emulator (`firestore.security.test.cjs`) | Client `AdvisoryService` currently uses in-memory seed/list; `/advisories` Firestore rules are in place |
| Platform | Landing page, auth entry, responsive shell & UI-01B / UI-01C polish | Implemented | Unit/widget (`portal_entry_test.dart`: 24 cases, `citizen_home_activity_test.dart`: 12 cases) | `PortalLandingScreen` (web `/`), `CitizenEntryScreen` (mobile `/`), `LoginScreen` (no role picker, `Back` hyperlink), Roboto typography, reusable `SkeletonLoader` widgets, global `360px` minimum-width horizontal scroll guard |
| Platform | Firebase initialization & emulator opt-in | Implemented | Unit/widget (`82/82` Flutter, `6/6` init options) + Android debug APK build (`flutter build apk --debug`) | `firebase_emulator_config.dart` (`resolveInitOptions` uses native `Firebase.initializeApp()` on Android production, explicit Web/emulator options otherwise); `android.builtInKotlin=true` verified with AGP 9.1.0 |
| Platform | Photo optimization & Web/Android upload | Implemented | Unit/widget (`9/9` photo tests, `89/89` Flutter) + Web build (`flutter build web`) | Byte-based `Uint8List` optimization (`PhotoOptimizationService.optimizeBytes`) + `FirebaseStorageService.uploadPhotoBytes` (`putData`), zero `dart:io` in citizen upload path (`BUG-011`) |
| Platform | Offline pending-write indicator | Implemented | Static analysis | BUG-008 |

## 2. Panel recommendations

Tracked in `docs/PANEL_RECOMMENDATION_TRACKER.md`. PR-001 to PR-004 are **Not started** and waiting for researcher confirmation of the handwritten wording.

## 3. Roadmap

| Phase | Work | Status |
|---|---|---|
| 0 | Baseline: analyze, Dart tests, security tests | **Done** (2026-12-03) |
| 1 | User commits 47-file baseline (`ab96589`) | **Done** (2026-12-03) |
| 2 | Six project docs; correct stale docs and skill | **Done** (2026-12-03) |
| 3 | Repo hygiene & archive (`852d992`) | **Done** (2026-12-03) |
| 4 | Auth & security fixes: BUG-001–BUG-006, BUG-009, and Phase 4D.4 Staff Claims CLI committed (`00b1ce1`) | **Done** (2026-12-06) |
| 5A | Device/browser readiness fixes (5A.1B `a84b73c`, 5A.3 `7179bd7`, 5A.4 `9f702a4`, 5A.5A `c474bce` committed; 5A.5B `BUG-010` strict canonical agency validation implemented) | **In progress** |
| 5 | Panel recommendations, after confirmation | Blocked on researchers |
| 6 | Refactor large screens, test-first | Not started |
| 7 | Release builds and deployment (approval required) | Not started |

## 4. Repository state

- Synced to post-`d5cc4f9` defense-readiness state (NEW-001, P1 UI/workflow fixes, UI-01B/UI-01C polish, Admin Personnel honest state, portable security test paths, and expanded widget tests).
- Deployed production rules (`firestore.rules` requiring `incidentTime`, `storage.rules`), live staff `isActive: true` claims (`LIVE-001`), and Android Firebase Console SHA-1/SHA-256 fingerprints (`LIVE-002`) require separate owner verification/deployment.
