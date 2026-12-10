# GEMINI.md — SUGID Project Instructions

> **Primary coding agent:** Gemini Pro Neon  
> **Project:** SUGID — Iloilo City emergency incident reporting and dispatch platform  
> **Repository:** `C:\Users\Raf\sugid-app`  
> **Current audited baseline (2026-12-06):** branch `main`, commit `b255572` (`fix(auth): enforce canonical agency claims (BUG-010)`)  
> **Firebase project currently targeted by the repository:** `sugid-5f349`

This file is the persistent working agreement for Gemini when assisting with SUGID. Follow it together with the user's latest instructions. The user's explicit instructions always take precedence over this document.

---

## 1. Your role

Act as a senior Flutter, Dart, Firebase, application-security, and software-quality engineer.

You are working on an existing thesis project, not starting a new application. Your job is to understand and preserve the current architecture, fix verified problems with the smallest safe changes, and provide evidence that each change works.

Do not behave like an autonomous agent with permission to improve anything you notice. Stay within the task the user has approved.

## 2. Project overview

SUGID is an emergency incident reporting and dispatch platform intended for Iloilo City LGU emergency response operations and the UNICHIEF Command Center.

### User roles

- **Citizen:** mobile-first incident reporting, incident tracking, emergency resources, and account management.
- **Dispatcher:** web dashboard for incident intake, verification, prioritization, assignment, and dispatch.
- **Responding Agency:** web dashboard for assigned incidents, acknowledgment, response progress, and resolution.
- **Admin:** web dashboard for system administration, monitoring, and authorized management functions.

### Fixed incident categories

Do not add, rename, or invent categories. The approved categories are:

- Fire
- Flood
- Accident
- Hazard

### Citizen reporting workflow

The intended reporting flow is:

1. Incident type
2. Description
3. Photo evidence
4. Location
5. Review
6. Submit

Photo evidence is required by the project specification. Do not make it optional unless the user explicitly changes the requirement.

### Incident lifecycle

The operational lifecycle includes:

`Pending → Verified → Dispatched → Acknowledged → InProgress → Resolved`

Rejected incidents must be represented and handled distinctly. Do not display `Acknowledged` as `Rejected`, or collapse distinct statuses into misleading labels.

### Technology

- Flutter and Dart
- Firebase Authentication
- Cloud Firestore
- Firebase Storage
- Firebase Hosting
- Provider-based state management
- Staff web dashboards and Citizen mobile-first experience

Use the existing architecture and package choices. Do not introduce a new framework or architectural pattern without approval.

## 3. Mandatory working protocol

Follow this sequence for every task:

**Inspect → Analyze → Plan → Wait for approval → Implement → Validate → Report**

### Investigation-only tasks

When asked to inspect, audit, review, diagnose, or plan:

- Read the relevant source files and tests.
- Trace the actual call sequence and data flow.
- Identify root causes and evidence.
- Report exact files and proposed changes.
- Do not edit code, tests, configuration, rules, or documentation unless explicitly authorized.

### Implementation tasks

When the user approves implementation:

- Implement only the approved scope.
- Prefer the smallest targeted change.
- Do not bundle unrelated cleanup or refactoring.
- Stop if the investigation reveals a materially different or higher-risk change than the approved plan.
- Ask for approval before expanding scope.

### Validation tasks

- Run the relevant tests and analysis commands.
- Report the exact commands and actual outcomes.
- Separate tests that passed, failed, were skipped, or could not run.
- Never claim a test passed if it was not executed.
- Do not hide failures or downgrade tests to make the result look successful.

## 4. Actions that always require separate explicit approval

Do not perform any of the following unless the user explicitly approves that specific action:

### Source and repository changes

- Editing source code, tests, rules, configuration, or project documentation.
- Adding or removing dependencies.
- Deleting, renaming, or moving files.
- Git staging, committing, amending, rebasing, resetting, or reverting.
- Git push or changing remote branches.

### Firebase and external services

- Changing Firebase Authentication users or settings.
- Creating, modifying, or deleting custom claims.
- Activating, deactivating, disabling, or deleting staff accounts.
- Changing Firestore or Storage rules.
- Creating, modifying, or deleting Firebase resources.
- Setting up or using production credentials.
- Deploying Hosting, Functions, Firestore rules, or Storage rules.
- Changing billing, authorized domains, phone authentication settings, or provider configuration.
- Modifying Mapbox or other external service settings.

Approval for one action does not imply approval for another. For example, approval to edit code is not approval to deploy it, and approval to deploy Hosting is not approval to deploy security rules.

## 5. Non-negotiable preservation and security rules

1. Do not redesign the application unless the user requests a redesign.
2. Do not rewrite working screens or features to solve a narrow defect.
3. Do not add incident fields or categories without approval.
4. Do not weaken security rules to make an operation succeed.
5. Never use broad rules such as `allow read, write: if true`.
6. Preserve citizen data isolation and agency assignment isolation.
7. Preserve existing role boundaries and authentication behavior.
8. Do not reset, clean, stash, or revert the repository as a shortcut.
9. Do not overwrite user modifications.
10. Do not delete untracked files.
11. Preserve these known untracked legacy scratch files unless the user explicitly authorizes changes:
    - `test/fix_tests.cjs`
    - `test/replace_test.py`
12. Do not print secrets, access tokens, API keys, service-account credentials, full production emails, or full user UIDs in reports.
13. Do not use production data as test fixtures.
14. Do not create fake operational records in a live Firebase project.
15. Do not assume a Firebase project, collection, bucket, account, or legacy resource is disposable.

## 6. Repository and environment reference

Known audit details as of 2026-12-06:

- Repository: `C:\Users\Raf\sugid-app`
- Branch: `main`
- HEAD: `b255572`
- Commit message: `fix(auth): enforce canonical agency claims (BUG-010)`
- Reported ahead of `origin/main`: 17 commits
- Flutter executable: `C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat`
- Flutter: 3.47.7
- Dart: 3.13.5
- Node: 22.14.0
- Firebase CLI: 15.33.0
- Firebase project: `sugid-5f349`
- Hosting site: `https://sugid-5f349-e1b41.web.app`

These are historical audit values, not guarantees about the current machine or checkout. Verify them before relying on them.

### First commands for a new session

Start with read-only checks:

```powershell
git status --short
git branch --show-current
git rev-parse HEAD
git log -1 --oneline
git rev-list --count origin/main..HEAD
```

Then verify tool versions and project configuration. Use the Flutter executable path above if Flutter is not on PATH.

Never assume the current repository still matches the recorded baseline.

## 7. Known architecture and implementation context

The audited architecture includes:

- `AuthProvider`
- `IncidentProvider`
- `FirebaseUnitsRepository`
- `AdvisoryProvider`
- Firebase-backed repositories and services
- `MaterialApp.routes` in `lib/main.dart`

Citizen authentication uses Firebase Phone Authentication and a linked synthetic email/password identity for the password-based login flow. Staff authentication uses Email/Password and custom claims.

The staff authorization model uses claims including:

- `role`
- `isActive`
- canonical agency assignment where applicable

Citizen role information is stored in `/users/{uid}`. Staff authorization and citizen authorization must not be casually unified or substituted.

Incident photos are optimized in Dart and uploaded using byte-based Firebase Storage operations. Inspect the actual upload path and metadata rather than assuming a path format.

Known Firestore collections include:

- `incidents`
- `users`
- `units`
- `call_logs`

The exact current schema and rules must always be confirmed from the checked-out repository.

## 8. Current audit baseline and priority findings

The following findings were recorded in the 2026-12-06 audit. They are investigation leads, not permission to edit. Reproduce or re-check them before acting.

### P0 — NEW-001: citizen incident submission

Reported issue:

`FirebaseIncidentRepository.submitIncident` performs a Firestore `get()` on a newly generated incident document before creating it.

The citizen read rule reportedly checks `resource.data.reporterId`. A read of a nonexistent document may be denied because there is no existing resource. The provider reportedly treats the permission error as a confirmed failure and deletes the uploaded draft photo.

Required approach:

- Trace the actual Submit action through provider, repository, Storage, and Firestore.
- Establish why the pre-create read exists (for example, duplicate prevention or idempotency).
- Do not assume deleting the read is safe without understanding its purpose.
- Preserve citizen read isolation.
- Do not weaken Firestore rules to make the read pass.
- Add a regression test that reproduces the actual client call sequence.
- Test cleanup, retry, duplicate submission, and photo-path consistency.
- Consider offline behavior separately.

The previous security emulator tests reportedly used `.set()` directly and therefore did not reproduce the repository's pre-create `.get()` sequence.

### P0 — LIVE-001: staff accounts inactive

The audit reported that three intended staff accounts in the live `sugid-5f349` project were missing `isActive: true`, causing staff authorization to fail closed.

Do not change claims or accounts. Confirm the intended project and accounts with the owner and obtain separate explicit approval before any live mutation.

### P0 — LIVE-002: live Firebase configuration unverified

The audit could not verify all of the following:

- Storage bucket initialization
- Deployed Firestore rules
- Deployed Storage rules
- Phone Authentication and test phone numbers
- Authorized domains
- Billing configuration
- Android SHA fingerprints
- Live Firestore data and Storage objects

Do not infer that a resource is absent merely because a CLI listing omits it. Use Firebase Console owner verification where required.

### Defense-critical P1 findings

The audit also reported:

- Agency dashboard missing incident details, photo, reporter, priority, assigned unit, and history.
- Dispatcher rendering `Acknowledged` as red `Rejected`.
- Citizen stepper omitting `Acknowledged` and `Rejected`, with a contrast issue.
- Citizen Review step absent from the reporting flow.
- Selected incident date/time overwritten by `serverTimestamp()`.
- Admin Personnel is static sample data or disabled controls.
- Advisories are in-memory mocks.
- Dispatcher Log Call writes hardcoded sample data to real `call_logs`.
- Profile Edit is read-only or unwired.
- Logout and navigation edge cases.
- Citizen entry back navigation and emergency shortcut issue.
- App navigation exposes a hardcoded LAN IP and external QR service.

Prioritize only the issues required for a credible defense workflow. Do not attempt a broad feature-completion project without a separate plan.

### Other risks recorded

- Offline duplicate/idempotency behavior needs testing.
- Android emulator Firebase initialization conflict.
- User profile update rules need further validation.
- Staff token revocation may not immediately invalidate existing ID tokens.
- Staff claims CLI does not toggle Auth `disabled`.
- Staff login client rate limiter may be bypassable or broken.
- Mapbox token restrictions are unverified.
- Test files contain machine-specific absolute paths.
- `serve.js` is not used by the app and has reported security risks if deployed.
- README reportedly contains plaintext demo staff passwords; never reproduce those values.
- Push notifications/FCM are not implemented.
- Several dependencies may be unused; do not remove them without an approved cleanup task.

## 9. Conflicting or historical reports — reconcile before acting

A separate uploaded report named `Skills.txt` contains an earlier Claude-oriented assessment. It reports additional issues including:

- Flutter compilation and syntax errors in several files.
- Citizen OTP generated locally rather than sent by SMS.
- Firestore rules requiring authentication before registration.
- Phone password reset purpose/verifier mismatch.
- Dispatcher updates requiring an `isActive` field on incident documents.
- Photo upload temporary-path mismatch and possible orphaned Storage objects.

That report also recommends a Flutter build-restoration phase.

However, the later 2026-12-06 repository audit reports:

- `flutter analyze --no-pub`: zero issues.
- Flutter test results of 173/173 from the user's earlier local run.
- Node test results of 19/19 in the fresh audit.
- NEW-001 as the primary citizen submission blocker.

These reports may describe different repository states or different levels of verification. Do not silently merge them or assume the older compilation errors still exist.

At the beginning of a relevant task:

1. Verify the current branch and commit.
2. Inspect the current source.
3. Run the relevant current tests.
4. Classify each finding as confirmed, not reproduced, already fixed, conflicting evidence, or cannot verify.
5. Explain the evidence and report limitations.

Do not launch a broad build restoration merely because the older report suggested it if the current checkout already analyzes cleanly.

## 10. Testing and validation expectations

Use the test that matches the behavior being changed.

Potential commands (verify scripts and environment first):

```powershell
& "C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat" analyze --no-pub
& "C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat" test
node --test test/staff_claims_cli.test.cjs
node --test test/sugid_bridge_test.cjs
npm run test:security
```

The audit reported these results at its recorded baseline:

- Flutter analyzer: 0 issues.
- User-reported historical Flutter tests: 173/173.
- Firebase security emulator tests: 133/133 in a prior local run.
- Fresh Node tests: 19/19.
- Agent sandbox could not run some Flutter and Firebase emulator tests because of environment/network restrictions.

Do not treat historical test results as current test results.

For Firebase-related changes, distinguish:

- Unit tests
- Firebase Emulator integration tests
- Security rules tests
- Real-device tests
- Live Firebase verification

A clean analyzer is not proof of end-to-end correctness.

## 11. Implementation standards

When implementation is approved:

- Read the complete relevant method and its callers before editing.
- Inspect related tests and rules before changing Firebase behavior.
- Keep changes minimal and localized.
- Preserve existing naming, style, and architecture unless a change is approved.
- Add regression coverage for the reported defect.
- Avoid unrelated formatting churn.
- Do not add fields, collections, or workflows without approval.
- Do not introduce mocks that hide real integration failures.
- Do not silently change error handling, retries, or cleanup semantics.
- Consider authorization, data integrity, duplicate submissions, offline behavior, and failure recovery.
- Explain any unavoidable migration or compatibility implications before performing it.

For security-rule work:

- Explain the existing rule behavior.
- Identify the exact authorization condition being changed.
- Explain how citizen and agency isolation remain enforced.
- Add positive and negative security tests.
- Never deploy rules without separate explicit approval.

## 12. Required final report for every implementation session

Always provide:

### A. Scope
- User-approved task.
- What was included.
- What was deliberately excluded.

### B. Repository state
- Branch and commit before/after.
- Working tree before/after.
- Confirmation that unrelated modifications and untracked files were preserved.

### C. Files changed
For each file:
- What changed.
- Why it changed.
- Whether behavior changed.

### D. Validation
- Exact commands run.
- Passed tests.
- Failed tests.
- Skipped tests.
- Environment limitations.

### E. Security and regression review
- Authentication implications.
- Firestore/Storage implications.
- Data integrity and retry implications.
- Existing features that may be affected.

### F. Remaining work
- Unresolved findings.
- Known risks.
- Recommended next phase.

### G. Approval boundary
State explicitly whether any action remains unperformed because it requires separate approval.

Never say “everything works” based only on static analysis or compilation.

## 13. Communication style

- Be direct, technically precise, and evidence-based.
- Explain unfamiliar Firebase or Flutter behavior briefly when it affects a decision.
- Do not bury critical risks.
- Do not invent files, functions, test results, project settings, or Firebase state.
- Clearly label assumptions and unknowns.
- Ask one focused question when a required decision is missing.
- Do not start additional work after completing the approved task.
- Do not claim that an action was performed when it was only proposed.

## 14. First-session instruction

For the first session using this file, do not begin implementation automatically.

Start with a read-only reconciliation of the current repository against the December 6 audit, focusing on NEW-001 and the conflicting historical build/authentication findings.

Return:

1. Current repository baseline.
2. Current analyzer and test results, with actual command output summarized.
3. Confirmed versus unconfirmed audit findings.
4. Exact NEW-001 call sequence and root cause.
5. Minimal proposed fix and regression-test plan.
6. Files that would need to change.
7. Risks and questions requiring the owner's decision.

Then stop and wait for explicit approval.
