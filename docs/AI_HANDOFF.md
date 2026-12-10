# SUGID — AI Handoff

> **Read this first** in every new session, then `git status --short`. Do not re-investigate items marked verified unless the related code has changed.

## Last session — 2026-12-10 (Post-`d5cc4f9` Sync & Defense Readiness)

**Tasks completed:**
- **Admin Personnel honest state:** Removed the 4 hardcoded fabricated `_staffMembers` rows from `lib/screens/admin/admin_dashboard.dart`, replaced them with the real signed-in administrator card (`AuthProvider.currentUser`) and an honest Firebase Auth / `npm run staff:claims` management notice, and added `test/admin_dashboard_test.dart`.
- **Portable security test paths:** Replaced hardcoded `C:/Users/Raf/sugid-app/*.rules` paths in `test/security/firestore.security.test.cjs` and `test/security/storage.security.test.cjs` with `path.resolve(__dirname, '../../...')`.
- **Docs sync:** Updated `docs/DEVELOPMENT_STATUS.md`, `docs/QA_TEST_PLAN.md`, `docs/SYSTEM_ARCHITECTURE.md`, and `docs/AI_HANDOFF.md` to match the post-`d5cc4f9` app (routes, landing page, staff sign-in, UI-01B/UI-01C, NEW-001 fix, Admin Personnel honest state, and current test inventory: 21 Dart test files / 258+ cases, 19 Node unit tests, 170 Mocha security tests).
- **Dashboard & Report widget test coverage:** Verified existing `test/dispatcher_status_test.dart` and `test/report_screen_test.dart` coverage and added focused regression assertions for status/workflow coverage.

**Test runs (current session):**
- `node --test test/staff_claims_cli.test.cjs`: **17/17 passed**.
- `node --test test/sugid_bridge_test.cjs`: **2/2 passed**.
- `flutter analyze`, `flutter test`, and `npm run test:security`: require local execution on a machine with Flutter SDK on `PATH` and Firebase Emulators running.

**Key findings:**
- Existing production staff accounts using legacy short-code `agency` claims (e.g. `'ICER'`, `'BFP'`) will be rejected by strict Option A validation until audited and normalized to canonical names via `scripts/staff_claims_cli.cjs` during Phase 5B.

## Environment notes

- Flutter: `C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat` (not on `PATH`).
- `flutter test` and Firebase Emulator tests (`npm run test:security`) **cannot reach `127.0.0.1` inside the agent sandbox** (WebSocket HTTP 403 / proxy `127.0.0.1:62763` status 400). Ask the user to run them locally.
- `flutter analyze` works in the sandbox (~2 minutes).
- Emulators: `firebase emulators:start --project demo-sugid`; security tests: `npm run test:security`.

## Known unresolved issues

BUG-007, BUG-008, and Android emulator `FirebaseInitProvider` conflict (see `BUG_TRACKER.md`; BUG-001–BUG-006, BUG-009–BUG-013 are verified locally, not yet deployed/verified in live browser/device or production).

## Exact next recommended task

1. Run `flutter analyze`, `flutter test`, and `npm run test:security` locally against the Firebase Emulators.
2. Perform the Android physical-device smoke test (`flutter build apk --debug`, install via `adb`, test layout, camera/photo picker, `/emergency` dialer, and Citizen screens).
3. Complete live Firebase Console checks (`LIVE-001` staff `isActive: true` claims, `LIVE-002` Storage/rules/Phone Auth/authorized domains) and end-to-end Citizen → Dispatcher → Agency → Admin sign-off.

## Approvals still required

- Separate authorization for live staff claims mutations, production rules deployment (`firestore.rules` / `storage.rules`), Firebase Console changes, or Hosting deployment.
