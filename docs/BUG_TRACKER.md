# SUGID — Bug Tracker

> Single source of truth for confirmed and suspected defects. Replaces `docs/archive/architecture/KNOWN_ISSUES.md`.
> Evidence levels: **Code-confirmed** (read in source), **Emulator-confirmed**, **Suspected** (inferred from source vs rules; needs a reproducing test).

| ID | Priority | Area | Title | Evidence | Status |
|---|---|---|---|---|---|
| BUG-001 | High | Storage / Auth | Citizen photo upload rule requires a `role` custom claim that citizens never receive | Emulator-confirmed | Resolved (Emulator-verified) |
| BUG-002 | High | Auth / Firestore | Citizen sign-up profile write diverged from Phone Auth `/users/{uid}` rules | Emulator-confirmed | Resolved locally — Stages A, B & C verified (`71/71` Flutter, `94/94` security; not production) |
| BUG-003 | High | Auth / Security | App-level OTP in `phone_verifications` retired (replaced with Firebase Phone Auth; `firestore.rules` set to `allow read, write: if false`) | Emulator-confirmed | Resolved locally (`71/71` Flutter, `94/94` security; not production) |
| BUG-004 | High | Auth | Phone-based password reset replaced with Firebase Phone Auth OTP + `updatePassword()` on existing UID | Emulator-confirmed | Resolved locally (`71/71` Flutter, `94/94` security; not production) |
| BUG-005 | Low | Storage rules | `isActive` evaluation errors in `storage.rules` (lines 51, 77, 84) | Emulator-confirmed | Resolved (Emulator-verified, `94/94`; not production) |
| BUG-006 | Low | Routing | `/agency/dashboard` has no client role guard | Code-confirmed | Resolved (Unit/widget-verified, `10/10` portal tests, `76/76` Flutter) |
| BUG-007 | Low | Config | Mapbox public token hard-coded in `constants.dart` | Code-confirmed | Open (verify restrictions) |
| BUG-008 | Medium | Offline | No idempotency key or durable queue for offline report submission | Code-confirmed (per skill; re-check before fixing) | Open |
| BUG-009 | Medium | Firestore rules | `call_logs` `allow create` operator precedence let dispatchers bypass field allowlist and server timestamp | Emulator-confirmed | Resolved (Emulator-verified `133/133`, committed `a793213`; not production) |
| BUG-010 | Low | Auth / Client | Hardcoded `_currentUser?.department != 'ICER'` check in `AuthProvider.loginStaffRbac` when `role == 'agency'` | Code-confirmed | Resolved locally (Phase 5A.5B Option A: `flutter analyze`, `40/40` auth tests, `19/19` widget tests, `173/173` Flutter, `17/17` CLI, `2/2` bridge passed; not production-verified) |
| BUG-011 | High | Web / Storage / HTML | Citizen photo upload uses `dart:io`/`putFile` (crashes on Flutter Web) and `web/index.html` omits `</head><body>` | Code-confirmed | Resolved locally (Phase 5A.3 committed `7179bd7`; live browser/device E2E pending) |
| BUG-012 | Medium | Validation / Data integrity | `SecurityValidators` rejects ordinary emergency descriptions (`send`, `end`, `charred`, parentheses), rejects `+63` in `isValidPhMobile`, and HTML-encodes stored plain text (`/`, `'`) | Code-confirmed | Resolved locally (Phase 5A.4 / 5A.4.1: `flutter analyze`, `39/39` validator tests, `144/144` Flutter tests passed) |
| BUG-013 | Medium | Storage / Lifecycle | Abandoned draft photos on `ReportScreen` dispose or late upload completion remain orphaned in Storage | Code-confirmed | Resolved locally (Phase 5A.4 / 5A.4.1: `DraftPhotoLifecycle` + uncertain-state replacement fix; `flutter analyze`, `16/16` cleanup tests, `144/144` Flutter tests passed) |

---

## BUG-001 — Citizen Storage uploads denied in production

- **Where:** `storage.rules` lines 10–14, 33–40 check `request.auth.token.role == 'citizen'`.
- **Why:** Citizens sign up with email/password (`firebase_citizen_auth_service.dart:140`). The repo has no Cloud Functions or other code that sets custom claims for citizens. Their role lives only in `users/{uid}`.
- **Why old tests passed:** `test/security/storage.security.test.cjs` lines 71–172 mint citizen tokens with a synthetic `role: 'citizen'` claim, which real citizens don't have.
- **Emulator reproduction (2026-12-03, user-run):**
  - **Test:** `Realistic Citizen Photo Upload (BUG-001 Regression)` → `allows realistic citizen without role claim to upload to own UID path (BUG-001)` (`test/security/storage.security.test.cjs`).
  - **Token & path:** `{ email: 'citizen@example.com', email_verified: true }` (no `role` claim), `users/citizen-real-001` seeded as `role: 'citizen', isActive: true`; path `incident_photos/INC-BUG001/citizen-real-001_1700000000000.jpg`.
  - **Actual result:** Failed (denied by `storage.rules`). Defect **confirmed**.
  - **Remaining uncertainty:** None on the denial cause; fix design (e.g. `firestore.get()` on `users/{uid}`) must preserve citizen ownership and existing staff/agency isolation.
- **Impact:** Photo is mandatory, so citizen incident reporting fails end to end.
- **Fix verified locally against Firebase Emulators (`demo-sugid`, not production) on 2026-12-03:**
  - Replaced `request.auth.token.role == 'citizen'` in `storage.rules` with `isActiveCitizen()` (verifying `/databases/(default)/documents/users/$(request.auth.uid)` exists and has `role == 'citizen'` and `isActive == true`).
  - Made citizen uploads draft-only and immutable (`allow create` only when `!incidentExists(incidentId)`, no citizen `allow update`), and restricted citizen `allow delete` to draft objects only (`!incidentExists(incidentId)`), preventing post-submission evidence tampering or deletion.
  - Scoped citizen `allow read` with `isDraftOrOwnIncident(incidentId)` so existing incidents allow reads only when `reporterId == request.auth.uid`.
  - Preserved `photoName.matches('^' + request.auth.uid + '_.*')`, `image/.*`, `< 5MB`, and all staff/agency rules.
  - Expanded `test/security/storage.security.test.cjs` to seed `users/citizen-123` for citizen suites and test draft vs submitted immutability, cross-incident read/delete denial, own submitted photo read, and `read`/`delete`/`create` denial for inactive and missing-profile citizens.
  - **Verification results (user-run against local `demo-sugid` emulators; not deployed to or tested in production):**
    - `npx mocha --timeout 30000 test/security/storage.security.test.cjs`: **45 passing, 0 failing**.
    - `npm run test:security`: **84 passing, 1 failing** (only BUG-002 fails in Firestore).
    - End-to-end production citizen uploads still depend on fixing BUG-002 so `/users/{uid}` is created at sign-up.

## BUG-002 — Citizen profile creation denied

- **Where:** `firebase_citizen_auth_service.dart:156-164` writes `uid, email, fullName, barangay, role, isActive, createdAt`.
- **Rule:** `firestore.rules:290-308` (`allow create` on `/users/{userId}`) allows only `['uid', 'phoneNumber', 'fullName', 'barangay', 'role', 'isActive', 'createdAt']` (lines 292–300 `hasOnly(...)`) and requires `request.resource.data.phoneNumber == request.auth.token.phone_number` (line 302).
- **Root cause of rejection:** First failing condition is `hasOnly(...)` at lines 292–300 because `email` is not in the allowlist; additionally, `phoneNumber` is absent from the payload and `request.auth.token.phone_number` is undefined for email/password signups (line 302).
- **Emulator reproduction (2026-12-03, user-run):**
  - **Test:** `Citizen Profile Creation (BUG-002 Regression)` → `allows realistic citizen to create own profile with completeCitizenSignUp payload (BUG-002)` (`test/security/firestore.security.test.cjs`).
  - **Token & payload:** `{ email: 'juan.delacruz@example.com', email_verified: false }` (no `role` or `phone_number` claims); exact `completeCitizenSignUp` payload (`uid`, `email`, `fullName`, `barangay`, `role: 'citizen'`, `isActive: true`, `createdAt: serverTimestamp()`).
  - **Actual result:** Rejected at `firestore.rules` line 290 (`allow create` on `/users/{userId}`). Defect **confirmed**.
  - **Note on sibling test:** `denies citizen from assigning themselves a staff role on profile creation` hit a test-harness Firestore settings initialization error (calling `ctx.firestore()` repeatedly in a `for` loop). Fixed in `test/security/firestore.security.test.cjs` by caching `const citizenDb = ctx.firestore();` — pending local re-run.
  - **Remaining uncertainty:** Pending `PEND-002` decision in `DECISION_LOG.md` on whether `users/{uid}` should store `email`, optional `phoneNumber`, or both.
- **Impact:** Sign-up creates the Auth account but fails to create `/users/{uid}`, leaving `isCitizen()` false.
- **Next step / Stage A implementation (2026-12-03, pending local Dart & emulator verification):**
  - Architecture aligned per `DEC-007`/`DEC-008` (Phone Number + Password via Firebase Phone Auth + `linkWithCredential` with deterministic synthetic email `639XXXXXXXXX@auth.sugid.ph`; 7-field `/users/{uid}` profile).
  - Hardened `firestore.rules` `/users/{userId}` `allow create` (via `firestore-rules-author`): enforces `hasAll` + `hasOnly` on the 7 fields, `token.get('phone_number', null) is string`, `phoneNumber == token.phone_number`, non-empty bounded `fullName`/`barangay` (`<= 120`), `role == 'citizen'`, `isActive == true`, `createdAt == request.time`.
  - Updated `FirebaseCitizenAuthService` (Web `signInWithPhoneNumber`, Android `verifyPhoneNumber`, credential linking on same UID, `getIdToken(true)` before profile write, interrupted-registration retry, removed `phone_verifications` from registration), `AuthProvider`, and `CitizenAccountScreen` (removed email input from signup).
  - Updated `test/security/firestore.security.test.cjs` (8 tests for phone+claim create, missing/mismatched claim denial, empty fields, cross-user, role escalation, inactive, immutable update) and added `test/citizen_signup_stage_a_test.dart` (8 tests).
  - **Verification status (Stage A, B & C):** Stage A (`3d73e80`), Stage B (`fc2c224`), and Stage C (`pinput 6.0.2`, retired `phone_verifications` rules) verified locally (`71/71` Flutter, `flutter analyze` clean, `94/94` emulator security: 49 Firestore + 45 Storage). Not deployed to or verified in production.

## BUG-003 — App-level OTP design is insecure and non-functional

- **Where:** `firebase_citizen_auth_service.dart:53` and `:238`. The OTP is `100000 + (millisecondsSinceEpoch % 900000)`, which is predictable from the clock.
- The OTP is stored in Firestore `phone_verifications`. The rules let the owner read the document (so they can read the code) and update `purpose` to `verified` directly.
- No SMS is sent: the client never calls `serve.js` or any SMS API.
- The create rule requires a `phone_number` token claim, which users don't have at sign-up, so the write is likely denied.
- **Impact:** Phone verification provides no real assurance.
- **Next step:** Architecture decision. Options: server-side OTP via `serve.js` or a Cloud Function, or Firebase Phone Auth. Needs approval and a high-risk session.

## BUG-004 — Phone password reset broken

- **Where:** `firebase_citizen_auth_service.dart:220-367`.
- `sendPasswordResetCode` queries `users` by phone while unauthenticated, but the rules allow `list` for admins only.
- `resetPasswordWithPhoneCode` signs in using the **verification code as the password** (line 343). This always fails, so the user gets an auth error rather than the intended message.
- **Workaround present:** `sendPasswordResetEmail` (Firebase built-in).
- **Next step:** Remove or disable the phone reset UI until a server-side flow exists (Decision needed).

## BUG-005 — Storage rule evaluation errors

- The emulator logged `Property isActive is undefined on object` for tokens without `isActive` (originally lines 45 and 52; shifted to lines 51, 77, and 84 after BUG-001 helpers).
- The error failed closed, so it was not a security hole, but added emulator evaluation-error noise.
- **Phase 4D.1 fix (2026-12-05, emulator-verified locally — not production):** Replaced all 3 occurrences of `request.auth.token.isActive == true` in `storage.rules` (lines 51, 77, 84) with `request.auth.token.get('isActive', false) == true`, preserving identical fail-closed authorization. Confirmed locally via `npm run test:security` (**94 passing in 12s**: 49 Firestore + 45 Storage, including missing-`isActive` staff and claim-less citizen tests; zero Storage evaluation errors in Mocha output).

## BUG-006 — Agency route unguarded

- `lib/main.dart:120` `'/agency/dashboard': (context) => const AgencyDashboard()` lacked `_staffRoute(context, 'agency', ...)`, and `_staffRoute` did not check `user.isActive`.
- **Phase 4D.2 fix (2026-12-05, unit/widget-verified locally):** Wrapped `/agency/dashboard` in `_staffRoute(context, 'agency', const AgencyDashboard())`, added fail-closed `user != null && user.isActive` check in `_staffRoute` (matching `FirebaseStaffAuthService._staffProfile`, `AuthProvider.loginStaffRbac`, and `_restoreFirebaseSession`), and added 5 widget regression tests in `test/portal_entry_test.dart` (unauthenticated, citizen, dispatcher, inactive agency, active agency). Verified locally: `flutter test test/portal_entry_test.dart` **10/10**, full `flutter test` **76/76**, `flutter analyze --no-pub` clean.

## BUG-007 — Mapbox token in source

- `constants.dart:11-12`. Public `pk.` tokens are designed for clients, but confirm URL/app restrictions in the Mapbox account. The Firebase web config is public by design.

## BUG-008 — Offline submission resilience

- Firestore retries pending writes, but there is no idempotency key, durable queue, or photo retry. Duplicate submissions are possible.

## BUG-009 — `call_logs` create rule operator-precedence bypass

- **Where:** `firestore.rules:363` (`match /call_logs/{logId}` → `allow create`).
- **Why:** `isDispatcher() || isAdmin() && request.resource.data.keys().hasOnly([...]) && request.resource.data.createdAt == request.time` parsed as `isDispatcher() || (isAdmin() && ...)` because `&&` binds tighter than `||`. Any active dispatcher bypassed both the 10-field allowlist and `createdAt == request.time`.
- **Client compatibility check:** Verified `FirebaseUnitsRepository.addCallLog` (`lib/services/firebase_units_repository.dart:102-115`) writes the exact 10 allowlisted keys with `FieldValue.serverTimestamp()` for `createdAt`.
- **Phase 4D.3 fix (2026-12-05, committed `a793213`, not production):** Wrapped `(isDispatcher() || isAdmin())` in `firestore.rules:363` (via `firestore-rules-author`) and added 31 Firestore emulator tests in `test/security/firestore.security.test.cjs` covering `users` (get/list/delete), `advisories`, `units`, and `call_logs` (including dispatcher extra-field and client-timestamp regression tests).

## BUG-010 — Hardcoded `'ICER'` agency check in `AuthProvider.loginStaffRbac`

- **Where:** `lib/providers/auth_provider.dart:257`: `if (role == 'agency' && _currentUser?.department != 'ICER')`.
- **Why:** Previously bypassed by `LoginScreen` (`lib/screens/auth/login_screen.dart:63`), which passes `role: 'staff'`, and rejected all 6 canonical agency names whenever called with `role: 'agency'`.
- **Phase 5A.5B fix (2026-12-06, uncommitted — Option A per `DEC-012`):** Defined single-source `AppConstants.canonicalAgencies` + `AppConstants.isCanonicalAgency()` in `lib/config/constants.dart` (exact 6 canonical names matching `scripts/staff_claims_lib.cjs`), reused it in `DispatcherDashboard`, and enforced strict canonical agency + exact requested-agency validation in `AuthProvider.loginStaffRbac` (and canonical agency validation in `_restoreFirebaseSession`) whenever the authenticated user's resolved role is `'agency'`. Fails closed (`signOut()` + zero partial state) on missing, empty, whitespace, unrecognized, legacy short-code (`'ICER'`, `'BFP'`), mismatched, or inactive agency accounts without affecting dispatcher/admin accounts.
- **Verification:** `flutter analyze` passed (`No issues found`, `33.5s`), `node --test test/staff_claims_cli.test.cjs` (`17/17`) and `node --test test/sugid_bridge_test.cjs` (`2/2`) passed; user local PowerShell verified `test/auth_provider_restoration_test.dart` (`40/40`, `00:03`), `test/widget_test.dart` (`19/19`, `00:04`), and full `flutter test` (`173/173`, `00:24`). Rules/CLI untouched since last local emulator run (`133/133`). Not yet verified in production.

## BUG-011 — Web HTML structure and citizen photo upload `dart:io` / `putFile` incompatibility

- **Where:** `web/index.html`, `web/manifest.json`, `lib/screens/report/report_screen.dart`, `lib/services/photo_optimization_service.dart`, `lib/services/firebase_storage_service.dart`.
- **Root cause:** `web/index.html` opened `<head>` and closed `</body>` without `</head>` or `<body>` (and retained placeholder `"A new Flutter project."` metadata alongside `web/manifest.json`). The citizen photo pipeline unconditionally imported `dart:io` (`File`, `Directory.systemTemp`, `Platform.pathSeparator`, `ref.putFile`), which fails at runtime on Flutter Web.
- **Phase 5A.3 fix (2026-12-06, uncommitted):** Fixed `web/index.html` document structure and updated `web/index.html` / `web/manifest.json` descriptions; replaced `dart:io` file-based optimization/upload with byte-based `PhotoOptimizationService.optimizeBytes(Uint8List)`, `FirebaseStorageService.uploadPhotoBytes(Uint8List)` (`ref.putData` with `SettableMetadata`), and `XFile.readAsBytes()` in `ReportScreen`, preserving exact `incident_photos/{incidentId}/{reporterUid}_{timestamp}.jpg` paths, 5 MB limit, MIME checks, and Storage rules.
- **Verification:** `flutter analyze` passed (`No issues found`, `26.2s`), `flutter build web` succeeded (`141.2s`, `build/web/index.html` and `build/web/manifest.json` inspected), and user local PowerShell verified `flutter test test/photo_optimization_test.dart` (`9/9`) and full `flutter test` (`89/89`). Live browser/device E2E testing pending Phase 5B.

## BUG-012 — `SecurityValidators` false positives and plain-text HTML-entity corruption

- **Where:** `lib/utils/security_validators.dart` (used by `lib/screens/report/report_screen.dart` and `lib/screens/auth/citizen_account_screen.dart`).
- **Root cause:** `_sqlInjectionRegex` matched unanchored substrings (`char`, `end`, `alter`, `begin`) and bare `@`, `_commandInjectionRegex` / `_ldapInjectionRegex` rejected parentheses `()` and `&`, and `_sanitize()` HTML-encoded `'`, `/`, `&`, `"`, `<`, `>` before storing plain text in Firestore (rendered via plain Flutter `Text` widgets, causing literal `&#x27;` / `&#x2F;` corruption).
- **Phase 5A.4 fix (2026-12-06, uncommitted):** Refined SQLi, XSS, command-injection, and LDAP-injection patterns to target real injection constructs without blocking legitimate emergency prose/punctuation; fixed `_phMobileRegex` (`^(63|0)9\d{9}$`) so `+639XXXXXXXXX` passes after non-digit stripping; enforced empty/whitespace-only rejection; preserved plain text unmutated in `_sanitizePlainText()` while providing an explicit `encodeHtml()` helper for HTML sinks; added `!addressValidation.isValid` guard in `ReportScreen._submit()`. Added 39 tests in `test/security_validators_test.dart`.
- **Verification:** `flutter analyze` passed (`No issues found`, `19.4s`); user local PowerShell verified `test/security_validators_test.dart` + `test/draft_photo_cleanup_test.dart` (`53/53`, `00:04`) and full `flutter test` (`142/142`, `00:21`).

## BUG-013 — Abandoned draft photos left orphaned in Firebase Storage

- **Where:** `lib/screens/report/report_screen.dart`, `lib/providers/incident_provider.dart`.
- **Root cause:** `ReportScreen.dispose()` did not clean up unsubmitted draft photos when the user navigated away, and uploads completing after screen disposal were dropped without deleting the uploaded draft object.
- **Phase 5A.4 / 5A.4.1 fix (2026-12-06, uncommitted):** Added `DraftPhotoLifecycle` (`lib/services/draft_photo_lifecycle.dart`) tracking `empty | draft | submitting | committed | uncertain` states with ownership validation (`incident_photos/{incidentId}/{ownerUid}_*`), per-path cleanup deduplication, non-crashing cleanup handling, post-disposal upload cleanup, concurrent submit+dispose protection, uncertain-state replacement allowing a new draft to attach while keeping the uncertain photo permanently protected, and spinner reset on rejected attachment in `ReportScreen`. Exposed `lastSubmissionFailureConfirmed` and optional injectable `storageService` on `IncidentProvider`. Added 16 tests in `test/draft_photo_cleanup_test.dart`.
- **Verification:** `flutter analyze` passed (`No issues found`, `18.7s`); user local PowerShell verified `test/draft_photo_cleanup_test.dart` (`16/16`), `test/security_validators_test.dart` + `test/draft_photo_cleanup_test.dart` (`55/55`), and full `flutter test` (`144/144`).
