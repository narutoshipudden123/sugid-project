---
name: sugid-development
description: "Use when developing, reviewing, testing, or debugging SUGID, the Iloilo City emergency incident reporting and dispatch platform, including Flutter UI, Firebase Authentication, Firestore and Storage authorization, incident workflows, offline/pending-write behavior, OTP/SMS distinctions, and release validation."
---

# SUGID Development

Use this skill for work in the SUGID repository. SUGID serves citizens, dispatchers, agencies, and administrators in Iloilo City. Incident reporting, dispatch, authentication, and authorization are safety-sensitive.

## Source of truth

Inspect the current checkout before every change. When sources disagree, use this order:

1. Current application source code.
2. Current Firebase security rules and configuration.
3. Current automated tests and their actual execution results.
4. Current repository documentation.
5. Historical documentation and previous AI-generated summaries.

Separate implemented behavior from planned features, user requirements, and unverified assumptions. Start every session with `docs/AI_HANDOFF.md`, then use `docs/SYSTEM_ARCHITECTURE.md`, `docs/BUG_TRACKER.md`, and `docs/QA_TEST_PLAN.md`. Files under `docs/archive/architecture/` are historical design documents and are not authoritative.

## Current repository baseline

- This is a Flutter app using Provider, with a mobile-first browser experience and web target. Main code is under `lib/models`, `lib/providers`, `lib/services`, `lib/screens`, and `lib/widgets`.
- Firebase is initialized in `lib/main.dart`. Firestore persistence is enabled, and web Firebase Auth uses local persistence.
- Firebase Storage is implemented. `firebase_storage` and `image_picker` are dependencies; `storage.rules` and `lib/services/firebase_storage_service.dart` are authoritative.
- Incident categories, priorities, and exact case-sensitive statuses are defined in `lib/config/constants.dart`. Re-read them before editing.
- Firestore incident documents and serialization are defined by `lib/models/incident_model.dart` and `lib/services/firebase_incident_repository.dart`. `isServerConfirmed` is local metadata and must not be written to Firestore.
- Citizen incident submission currently requires a non-empty photo URL in `IncidentProvider`, `ReportScreen`, and the citizen `allow create` rule. Non-citizen-created incident documents may omit it under the current rule helper.
- Current trusted incident transitions are enforced by `firestore.rules`: `Pending` to `Verified` or `Rejected`, `Verified` to `Dispatched`, then assigned agency `Dispatched` to `Acknowledged` to `InProgress` to `Resolved`. Preserve history entries and assignment checks.

## Storage and photo handling

- Uploads use `incident_photos/{incidentId}/{reporterUid}_{timestamp}.jpg`. The service validates JPG/JPEG, PNG, or WEBP by file extension and limits files to under 5 MB before upload.
- Storage rules require citizen writes to use the authenticated citizen UID in the path and an image MIME type under 5 MB. Citizen reads and deletes are similarly restricted to their UID. The citizen Storage rules check a `role == 'citizen'` token claim, but citizens do not receive custom claims (see BUG-001 in `docs/BUG_TRACKER.md`).
- Dispatcher and admin Storage reads are role/claim based. Agency Storage reads and writes are assignment-scoped: the rule uses `firestore.get()` on the incident and compares `assignedAgency` with the `agency` claim. Emulator tests confirm agency isolation (2026-12-03).
- Staff Storage writes are currently allowed by role and image/size checks; inspect the live rule before changing this behavior.
- `ReportScreen` uploads evidence through `FirebaseStorageService`, then passes the download URL to `IncidentProvider`. The provider rejects an empty or whitespace-only URL, and citizen Firestore creation requires a non-empty string URL. Treat photos as mandatory at these current layers, not as optional.
- Check both client validation and rules when changing photo behavior. Do not weaken either boundary or expose download URLs in logs, screenshots, tests, or documentation.

## Authentication and authorization

- Staff Firebase authentication uses trusted custom claims from `FirebaseStaffAuthService`: `role` must be `dispatcher`, `admin`, or `agency`; agency accounts also require a non-empty `agency` claim. `isActive` is read from the custom claim and defaults to active when absent; explicitly false is inactive. It is not loaded from a staff Firestore profile.
- Firestore rules use trusted token claims for staff roles and agency matching. The agency workflow must match the incident `assignedAgency` to the authenticated `agency` claim.
- Citizen sign-in uses Firebase email/password and then verifies a Firestore `users/{uid}` profile with `role == citizen` and `isActive == true`. Citizen profile creation is owner-scoped by rules; client role changes are not allowed.
- Demo identities and local RBAC demo flows in `AuthService` are not Firebase authentication and must never authorize production Firestore or Storage access. `Try citizen demo — no SMS` is a local demo session.
- Never trust a client-selected role, agency, active flag, or display model as authorization. UI route guards do not replace Firebase Auth claims and rules.

## Offline, pending writes, and degraded dependencies

- Firestore persistence is enabled. `watchIncidents` includes metadata changes and marks an incident `isServerConfirmed == false` while `document.metadata.hasPendingWrites` is true.
- A locally visible pending write is not proof that the command center received the report. User messaging must distinguish queued/pending from server-confirmed and must never claim dispatch or responder receipt without server confirmation.
- The current repository does not provide a durable application queue, duplicate-submission idempotency key, explicit retry manager, or photo-upload retry workflow. Firestore may retry pending writes, but do not document this as a guaranteed end-to-end queue.
- Photo upload occurs before incident creation. A failed upload or failed Firestore write must be surfaced; inspect current cleanup behavior before adding retries. Do not assume a photo survives force-close or reconnect unless verified.
- Mapbox rendering, geocoding/search, GPS, and reverse geocoding depend on platform permissions, network, and configured services. A report requires a deliberately selected valid location; offline map/geocoding availability is not guaranteed.
- Test degraded behavior by disabling connectivity, submitting once, observing pending/unconfirmed UI, force-closing and reopening where supported, reconnecting, and checking whether exactly one server-confirmed document appears. Do not submit repeatedly while a pending write is unresolved.

## SMS and OTP distinctions

Keep these flows separate:

1. Firebase Phone Authentication is a Firebase capability and is not the current citizen sign-in implementation described by `FirebaseCitizenAuthService`.
2. The current app-level OTP is generated on the client from the clock, stored in `phone_verifications`, and checked on the client with cooldown/attempt limits. No SMS is sent by the client. It is not proof of phone ownership (see BUG-003 and BUG-004).
3. Citizen registration and normal return login use Firebase email/password; normal password login does not send an SMS on every login.
4. Demo/debug authentication uses local identities and bypasses real Firebase/SMS flows.
5. `serve.js` contains a separate UniSMS HTTP endpoint with server-side API-key configuration, in-memory OTP storage, expiry, cooldown, and attempt limits. Its existence or configured environment variables do not prove that the Flutter citizen flow calls it or that SMS fallback works.

Never copy OTPs, API keys, or credentials into logs, tests, screenshots, generated documentation, or this skill. Treat the client-side Firestore OTP design as a production-readiness risk when reviewing authentication.

## Incident workflow and authorization

Trace incident work from screen to provider to repository to Firestore rules. Preserve exact field names, timestamps, status spelling, history shape, ownership filters, and `isServerConfirmed` semantics.

- Citizens may read only their own incidents.
- Dispatchers/admins use trusted role claims for verification, rejection, assignment, and status updates.
- Agencies may update only incidents assigned to their trusted agency claim.
- Preserve `Pending → Verified|Rejected → Dispatched → Acknowledged → InProgress → Resolved` rules and required notes/history.
- Do not broaden reads, bypass rules, or use a client-selected agency to make a workflow appear successful.
- Duplicate merging is not available for Firebase-backed incidents in the current provider.

## Testing and regression prevention

Inspect `test/` and `docs/QA_TEST_PLAN.md` before claiming coverage. Dart tests: `widget_test.dart`, `auth_provider_restoration_test.dart`, `citizen_signup_stage_a_test.dart`, `citizen_login_stage_b_test.dart`, `portal_entry_test.dart`, `photo_optimization_test.dart` (dev test fakes `firebase_auth_mocks` and `fake_cloud_firestore` are available alongside `mockito`). Emulator security tests: `test/security/*.test.cjs` (run with `npm run test:security` against the `demo-sugid` emulators). `flutter test` cannot load suites inside the AI agent sandbox; ask the user to run it. Never claim a suite passed unless it was actually run.

Use this regression checklist as applicable:

- Citizen entry, Firebase citizen authentication, profile ownership, and local demo entry.
- Staff login, invalid role rejection, agency claim validation, and inactive-claim behavior.
- Citizen incident creation with valid location and required photo; missing/blank photo rejection.
- Firestore citizen ownership isolation and Storage citizen path ownership.
- Dispatcher verification/rejection and assignment; agency acknowledgement, progress, and resolution.
- Exact status transitions, history integrity, and resolution-note requirements.
- Storage MIME/size checks and the broader staff-read limitation.
- Offline/pending-write, reconnect, force-close/reopen, and no-duplicate submission behavior.
- Responsive mobile and desktop layouts, including report and staff dashboards.
- Re-test existing working behavior after each focused change.

## Release readiness

Before release, record actual results for:

- `flutter analyze` and relevant automated Flutter tests.
- Android APK build, if an Android artifact is requested.
- Firebase project/options, Auth providers, Firestore/Storage rules, and required web configuration.
- Android application ID/package identity.
- Signing configuration and secret handling.
- Hosting build output and deployment approval.

Run the smallest relevant checks first, then broaden as needed. Never deploy Firebase resources, hosting, or application artifacts; commit; or push without separate explicit approval.

## Required workflow and change control

1. Check `git status --short` and the current diff.
2. Read relevant source, rules, tests, and documentation; identify stale claims.
3. State the concrete outcome and distinguish evidence from requirements.
4. Obtain approval before unrelated redesigns, schema changes, authorization changes, or dependency additions.
5. Implement focused changes using existing services, models, routes, and design patterns.
6. Validate with relevant analysis/tests/builds and report unrun checks honestly.
7. Review final diff and worktree status. Preserve unrelated changes and never reset, stash, clean, delete, commit, or push without approval.

## Anti-hallucination and non-repeating execution

Adapted from spec-driven (`spec-kit`) and disciplined TDD (`superpowers`) workflows:

1. **Read before asserting:** Never invent symbol names, file paths, package APIs, or test results—read the exact file or run the tool first.
2. **No repeated work:** Start from `docs/AI_HANDOFF.md` and `git log -n 5 --oneline`. Do not re-investigate or re-implement tasks already marked verified unless the related code changed.
3. **Atomic scope per phase:** Break work into one clear phase/checklist at a time with explicit done criteria. Do not mix unrelated refactors into an active auth or rules task.
4. **Hard retry ceiling:** If the same fix or test fails after 2–3 focused attempts, stop editing, report the exact failure output and root-cause hypothesis, and wait for user direction instead of looping.
5. **Verification before completion:** Never declare a feature working or a suite passing without fresh, directly observed tool output at the claimed verification level (Static analysis → Unit/widget → Emulator → Device/browser → Production).
