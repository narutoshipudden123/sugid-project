---
name: phase2_checklist
description: Phase 2 photo integration checklist
metadata:
  type: project
---

## Phase 2 — Photo Integration Checklist

### ✅ Completed

- [x] **Step 1A**: Prepare Firebase Storage service and rules
  - `firebase_storage_service.dart` implemented with `uploadPhotoFromDataUrl()`
  - `storage.rules` defined with citizen/dispatcher/agency access controls
  - 5MB size limit and image type enforcement

- [x] **Step 1B**: Integrate Storage uploads into `incident_provider.dart` and `report_screen.dart`
  - `incident_provider.submitIncident({required String photoUrl})` — required parameter
  - Empty photo URL rejected with error: "Photo evidence is required before submitting an incident."
  - `_attachedPhotoUrl` set after successful upload in `_pickPhotoFromDevice()`
  - Sign-in required before photo pick (lines 336-343)
  - 5MB size validation enforced
  - `_submit()` checks `_attachedPhotoUrl != null` before submitting
  - Prevents incident creation when photo upload fails

- [x] **Preserve compatibility with existing records**
  - `IncidentModel.photoUrl` is `String?` (nullable)
  - Existing Firestore records without photoUrl are preserved
  - `copyWith` and `fromMap` treat photoUrl as optional

- [x] **Firestore rules review**
  - `storage.rules`: Photo upload authorization by role and UID
  - `firestore.rules`: `allow create` does NOT require photoUrl (gap noted, not deployed per instructions)
  - Dart provider is the enforcement gatekeeper for app flow

- [x] **Inspect untracked backup files**
  - `report_screen_backup.dart` — untracked, contains `_simulatePhotoUpload()` 
  - `report_screen_backup_phase2.dart` — untracked, contains `_simulatePhotoUpload()`
  - `report_screen_orig.dart` — untracked, original backup
  - All three: **NOT deleted** per instructions; serve as reference/backup
  - "Select Verified Scene Preset" UI removed from active `report_screen.dart`

- [x] **`git diff --check`** — No whitespace errors

### 📋 Recommended (not yet done)

- [ ] Add tests for missing photo URLs and failed uploads to `test/widget_test.dart`
  - Test: submitting without photo URL fails with appropriate error
  - Test: failed upload handled gracefully

- [ ] Device/emulator testing of full photo flow:
  - Pick photo from device → upload to Storage → download URL → submit incident
  - Verify authorized access (citizen own photos only, dispatcher/admins all)

- [ ] Consider Firestore rules enhancement (deferred)
  - Currently: `allow create` does not require `photoUrl`
  - Option: Add `hasValidPhotoUrl()` function for citizen-created incidents
  - Per instructions: "Do not weaken existing rules or deploy anything"

### ⚠️ Known Gaps / Deferred

- [ ] Firestore `allow create` does not enforce `photoUrl` — gap noted, not deployed
- [ ] No tests for missing photo URLs or failed uploads
- [ ] Phase 3 end-to-end workflow not yet tested on device
- [ ] Optional enhancements (push notifications, offline reporting) deferred per roadmap

### ✅ Phase 2 Steps 1A and 1B: **READY for approval**