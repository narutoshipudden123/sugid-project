# SUGID — QA Test Plan and Results

## 1. How to run

From the repository root in PowerShell:

```powershell
flutter analyze
flutter test
node --test test/staff_claims_cli.test.cjs
node --test test/sugid_bridge_test.cjs

# Terminal 1
firebase emulators:start --project demo-sugid
# Terminal 2
npm run test:security
```

> [!NOTE]
> `flutter test` (WebSocket HTTP 403) and Firebase Emulator security tests (`npm run test:security`, proxy HTTP 400 / 14 UNAVAILABLE) are blocked inside the AI agent sandbox and must be executed locally in PowerShell. Results below distinguish agent-run checks from user local runs.

## 2. Latest verified results

| Date | Command | Result | Run by | Level |
|---|---|---|---|---|
| 2026-12-03 | `flutter analyze --no-pub` | No issues found | AI agent | Static analysis |
| 2026-12-03 | `node --test test/sugid_bridge_test.cjs` | 2 passed, 0 failed | AI agent | Unit (Node) |
| 2026-12-03 | `npx mocha --timeout 30000 test/security/storage.security.test.cjs` | 45 passed, 0 failed | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-03 | `npx mocha --timeout 30000 test/security/firestore.security.test.cjs --grep "BUG-002 Regression"` | 9 passed, 0 failed | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-03 | `npm run test:security` | 91 passed, 0 failed (Firestore 46, Storage 45) | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-03 | `flutter test test/citizen_signup_stage_a_test.dart` | 9 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget (Stage A pre-merge) |
| 2026-12-03 | `flutter test` | 51 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget (Stage A pre-merge) |
| 2026-12-05 | `flutter analyze` (post-Stage C + `pinput 6.0.2`) | No issues found (`34.8s`) | User (local PowerShell) | Static analysis |
| 2026-12-05 | `flutter test` (post-Stage C + `pinput 6.0.2`) | 71 passed, 0 failed (`00:26`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-05 | `npm run test:security` (post-Stage C `phone_verifications` lockdown) | 94 passed, 0 failed (`19s`, Firestore 49, Storage 45) | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-05 | `npm run test:security` (post-Phase 4D.1 `storage.rules` BUG-005) | 94 passed, 0 failed (`12s`, Firestore 49, Storage 45) | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-05 | `flutter analyze --no-pub` (post-Phase 4D.2 BUG-006) | No issues found (`20.0s`) | AI agent | Static analysis |
| 2026-12-05 | `flutter test test/portal_entry_test.dart` (post-Phase 4D.2) | 10 passed, 0 failed (`00:07`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-05 | `flutter test` (post-Phase 4D.2) | 76 passed, 0 failed (`00:17`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `npm run test:staff-claims` (Phase 4D.4 CLI unit tests) | 17 passed, 0 failed (`174ms`) | AI agent | Unit (Node) |
| 2026-12-06 | `node --test test/sugid_bridge_test.cjs` (Phase 4D.4 regression) | 2 passed, 0 failed (`152ms`) | AI agent | Unit (Node) |
| 2026-12-06 | `flutter analyze --no-pub` (Phase 4D.4 regression) | No issues found (`122.1s`) | AI agent | Static analysis |
| 2026-12-06 | `npm run test:security` (post-Phase 4D.4 Auth/Firestore/Storage Emulators) | 133 passed, 0 failed (`14s`; Firestore 80, Storage 45, Staff Claims Auth Emulator 8) | User (local emulators; sandbox-blocked) | Emulator (not production) |
| 2026-12-06 | `flutter test` (Phase 5A.1B `a84b73c`) | 82 passed, 0 failed (`00:19`; includes 6 `firebase_init_options_test.dart` cases) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter analyze` (Phase 5A.3 Web HTML & byte-based photo pipeline) | No issues found (`26.2s`) | AI agent | Static analysis |
| 2026-12-06 | `flutter build web` (Phase 5A.3 Web HTML & byte-based photo pipeline) | Succeeded (`141.2s`, `√ Built build\web`; inspected `build/web/index.html` & `manifest.json`) | AI agent | Web build |
| 2026-12-06 | `flutter test test/photo_optimization_test.dart` (Phase 5A.3) | 9 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test` (Phase 5A.3) | 89 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter analyze` (Phase 5A.4 `SecurityValidators` & `DraftPhotoLifecycle`) | No issues found (`19.4s`) | AI agent | Static analysis |
| 2026-12-06 | `flutter test test/security_validators_test.dart test/draft_photo_cleanup_test.dart` (Phase 5A.4) | 53 passed, 0 failed (`00:04`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test` (Phase 5A.4) | 142 passed, 0 failed (`00:21`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter analyze` (Phase 5A.4.1 uncertain-state replacement fix) | No issues found (`18.7s`) | AI agent | Static analysis |
| 2026-12-06 | `flutter test test/draft_photo_cleanup_test.dart` (Phase 5A.4.1) | 16 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test test/security_validators_test.dart test/draft_photo_cleanup_test.dart` (Phase 5A.4.1) | 55 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test` (Phase 5A.4.1) | 144 passed, 0 failed | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter analyze` (Phase 5A.5A Android Manifest fixes) | No issues found (`20.1s`) | AI agent | Static analysis |
| 2026-12-06 | `flutter test test/android_manifest_test.dart` (Phase 5A.5A) | 5 passed, 0 failed (`00:03`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test` (Phase 5A.5A) | 149 passed, 0 failed (`00:24`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter analyze` (Phase 5A.5B `BUG-010` strict agency validation) | No issues found (`33.5s`) | AI agent | Static analysis |
| 2026-12-06 | `node --test test/staff_claims_cli.test.cjs` (Phase 5A.5B regression) | 17 passed, 0 failed (`193ms`) | AI agent | Unit (Node) |
| 2026-12-06 | `node --test test/sugid_bridge_test.cjs` (Phase 5A.5B regression) | 2 passed, 0 failed (`145ms`) | AI agent | Unit (Node) |
| 2026-12-06 | `flutter test test/auth_provider_restoration_test.dart` (Phase 5A.5B) | 40 passed, 0 failed (`00:03`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test test/widget_test.dart` (Phase 5A.5B) | 19 passed, 0 failed (`00:04`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-06 | `flutter test` (Phase 5A.5B) | 173 passed, 0 failed (`00:24`) | User (local PowerShell; sandbox-blocked) | Unit/widget |
| 2026-12-10 | `node --test test/staff_claims_cli.test.cjs` | 17 passed, 0 failed | AI agent | Unit (Node) |
| 2026-12-10 | `node --test test/sugid_bridge_test.cjs` | 2 passed, 0 failed | AI agent | Unit (Node) |
| 2026-12-10 | `flutter analyze` / `flutter test` / `npm run test:security` (post-`d5cc4f9` + Admin Personnel / portable paths / widget tests) | Pending local run with Flutter SDK & Firebase Emulators | — | Local verification required |
| — | Device / browser manual testing | Not run | — | — |
| — | Production verification | Not run | — | — |

Code state: post-`d5cc4f9` (NEW-001, P1 defense fixes, UI-01B/UI-01C, Admin Personnel honest state, portable `test/security/` rules paths, and expanded widget tests).

## 3. Automated suites (current inventory)

| File | Cases | Covers |
|---|---:|---|
| `test/admin_dashboard_test.dart` | 2 | Admin Personnel honest state (no fabricated staff rows, real signed-in admin, Firebase Auth / `npm run staff:claims` notice, narrow viewport) |
| `test/agency_dashboard_test.dart` | 8 | Agency dashboard details, photo, reporter, priority, unit, `statusHistory`, and status transition guards |
| `test/android_manifest_test.dart` | 5 | Android Manifest (`SUGID` label, `ACTION_VIEW` `tel` query, preserved permissions) |
| `test/auth_provider_restoration_test.dart` | 39 | Auth session restoration + `BUG-010` strict canonical agency validation |
| `test/citizen_home_activity_test.dart` | 12 | Citizen Home & Activity tabs, live incident sync, loading/empty states (UI-01B) |
| `test/citizen_login_stage_b_test.dart` | 23 | Stage B citizen phone + password login & session restore |
| `test/citizen_profile_test.dart` | 7 | Citizen Profile edit, validation, and Firestore profile updates |
| `test/citizen_recovery_stage_c_test.dart` | 13 | Stage C Phone OTP password recovery (`Pinput` UI) |
| `test/citizen_signup_stage_a_test.dart` | 19 | Stage A citizen phone auth registration + `linkWithCredential` |
| `test/dispatcher_status_test.dart` | 11+ | Dispatcher status rendering (`Acknowledged` vs `Rejected`, unknown fallback, Log Call disabled) |
| `test/draft_photo_cleanup_test.dart` | 16 | `DraftPhotoLifecycle` & `IncidentProvider` cleanup integration |
| `test/firebase_incident_repository_test.dart` | 10 | NEW-001 create-first submission, idempotent retry recovery, photo cleanup semantics |
| `test/firebase_init_options_test.dart` | 6 | Android native init vs Web & emulator `demo-sugid` options |
| `test/firebase_units_repository_test.dart` | 5 | Dispatcher units Firestore repository |
| `test/incident_detail_screen_test.dart` | 4 | Citizen incident detail stepper (`Acknowledged`) and `Rejected` banner |
| `test/incident_time_integrity_test.dart` | 8 | Selected `incidentTime` preserved separately from `createdAt` `serverTimestamp()` |
| `test/photo_optimization_test.dart` | 9 | Byte-based `Uint8List` optimization & Storage upload |
| `test/portal_entry_test.dart` | 24 | Web `PortalLandingScreen`, `CitizenEntryScreen`, `LoginScreen`, route guards, restoration gate |
| `test/report_screen_test.dart` | 8+ | 6-step citizen reporting flow including Review step, draft photo lifecycle, and submission |
| `test/security_validators_test.dart` | 10 | Input sanitization and security validators |
| `test/widget_test.dart` | 19 | Core widgets and provider validation |
| `test/sugid_bridge_test.cjs` | 2 | `web/js/sugid_bridge.js` browser bridge |
| `test/staff_claims_cli.test.cjs` | 17 | Staff Claims CLI unit tests (`scripts/staff_claims_cli.cjs`) |
| `test/security/firestore.security.test.cjs` | 122 | Firestore rules (`incidents`, NEW-001 sequence, `incidentTime`, `users` profile updates, retired `phone_verifications`, `advisories`, `units`, `call_logs`; portable relative rules path) |
| `test/security/storage.security.test.cjs` | 40 | Storage rules (`incident_photos` ownership, MIME/size, draft immutability; portable relative rules path) |
| `test/security/staff_claims.emulator.test.cjs` | 8 | Staff Claims CLI Auth Emulator integration tests |

## 4. Coverage gaps (to add)

| Gap | Related bug / phase |
|---|---|
| Offline/pending-write and duplicate submission | BUG-008 |
| Manual device/browser test: citizen sign-up (real SMS) → report with photo → dispatcher verify → agency resolve | Phase 5 / End-to-end |

## 5. Regression checklist (per change)

- Citizen entry, sign-up, sign-in, profile ownership, demo entry.
- Staff login, invalid role rejection, agency claim, inactive claim.
- Citizen incident create with location and photo; blank photo rejected.
- Dispatcher verify/reject/dispatch; agency acknowledge/progress/resolve.
- Storage MIME/size and ownership.
- Mobile and desktop layouts for the changed screens.
