# SUGID — Known Issues, Technical Gaps & Prioritized Fixes

> [!WARNING]
> **Superseded on 2026-12-03 by `docs/BUG_TRACKER.md`.** This file is historical. ISS-01 (no Flutter SDK) and ISS-02 (no Git repository) are no longer true. Do not use this file as a source of truth.

> **Document Version:** 1.0.0  
> **Status:** Tracked Gaps & Prioritized Remediation Roadmap  
> **Review Date:** October 19, 2026  

---

## 1. Issue Tracking Matrix

| Issue ID | Category | Severity | Title | Impact | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **ISS-01** | Environment | **BLOCKER** | Flutter & Dart SDK missing from Host `PATH` | Blocks `flutter analyze`, `flutter test`, and local dev server execution. | Open / Action Required |
| **ISS-02** | Environment | **HIGH** | Git repository not initialized | Version control history and branch isolation are absent in the current workspace. | Open / Ready to Init |
| **ISS-03** | Auth / Web | **MEDIUM** | Flutter Web Phone OTP reCAPTCHA container requirement | Phone auth on Flutter Web requires invisible reCAPTCHA DOM integration. | Documented / Solved |
| **ISS-04** | Dispatch | **MEDIUM** | Spatial Incident Clustering under high density | During typhoons, overlapping incident pins in dense barangays need clustering. | Architecture Defined |
| **ISS-05** | Storage | **LOW** | Client-side image memory consumption on low-end mobile devices | Large photos from high-megapixel phone cameras can trigger memory spikes. | Architecture Defined |

---

## 2. In-Depth Issue Breakdown

### Issue ISS-01: Flutter & Dart SDK Missing from Host `PATH`
- **Symptom:** Executing `flutter analyze` or `flutter test` yields `CommandNotFoundException: The term 'flutter' is not recognized as the name of a cmdlet...`
- **Root Cause:** Flutter SDK is either not yet installed on this Windows workstation or its `bin` directory (e.g. `C:\src\flutter\bin` or `C:\flutter\bin`) has not been added to the system or user `PATH` environment variable.
- **Resolution Steps:**
  1. Download the Flutter SDK stable release for Windows from `https://docs.flutter.dev/get-started/install/windows/web`.
  2. Extract to a dedicated developer directory, e.g., `C:\flutter`.
  3. Add `C:\flutter\bin` to the user environment variable `PATH`.
  4. Run `flutter doctor` in a new PowerShell window to verify dependencies.

---

### Issue ISS-02: Git Repository Not Initialized in Workspace
- **Symptom:** Running `git status` in `c:\Users\TO GOD BE THE GLORY\Desktop\adiance web` returns `fatal: not a git repository`.
- **Root Cause:** The active folder is an uninitialized workspace.
- **Resolution Steps:**
  1. Run `git init`.
  2. Create standard `.gitignore` covering Flutter build artifacts, node modules, and Firebase secret keys.
  3. Commit the established architectural documentation baseline in `docs/architecture/`.

---

### Issue ISS-03: Flutter Web Phone OTP reCAPTCHA Container Requirement
- **Symptom:** On Flutter Web, `FirebaseAuth.instance.verifyPhoneNumber(...)` requires an invisible or visible reCAPTCHA verifier. If unconfigured in `web/index.html`, phone verification throws `auth/argument-error` or `auth/recaptcha-verifier-not-found`.
- **Resolution Steps:**
  1. In `web/index.html`, register the reCAPTCHA container:
     ```html
     <div id="recaptcha-container"></div>
     ```
  2. In `lib/services/auth_service.dart`, utilize `RecaptchaVerifier(container: 'recaptcha-container', size: RecaptchaVerifierSize.compact)`.

---

### Issue ISS-04: Spatial Marker Overlap in Dense Barangays
- **Symptom:** During a major disaster (such as a typhoon or river flooding in Iloilo City Proper, Jaro, or Mandurriao), multiple citizens submit reports within the same 50-meter radius, causing markers to stack and obscure one another.
- **Resolution Steps:**
  1. Configure marker clustering in the map widget or cluster pins by barangay jurisdiction when zoomed out.
  2. In the intake queue, implement a "Nearby Incidents" detector warning dispatchers: *"3 other incidents reported within 200m in the last 30 minutes."*

---

### Issue ISS-05: Mobile Browser Memory Spikes During Image Capture
- **Symptom:** Modern smartphones capture photos at 48+ megapixels (10MB–25MB uncompressed). Decoding these directly in a mobile web browser canvas can crash the browser tab on entry-level Android devices.
- **Resolution Steps:**
  1. In `lib/widgets/report/photo_uploader.dart`, utilize the HTML5 file reader with an offscreen canvas scaler to downscale the image to a maximum dimension of 1920px before base64/blob conversion.
  2. Compress to JPEG with 0.8 quality before transmission to `StorageService`.

---

## 3. Prioritized Fix Roadmap (Top 5 Next Steps)

```mermaid
gantt
    title SUGID Implementation & Remediation Roadmap
    dateFormat  YYYY-MM-DD
    section Phase 1: Environment & Baseline
    ISS-01: Provision Flutter SDK in PATH         :crit, active, p1, 2026-10-20, 1d
    ISS-02: Initialize Git & Commit Baseline      :p2, 2026-10-20, 1d
    section Phase 2: Core Scaffold & Models
    Initialize Flutter Web App Structure          :p3, 2026-10-21, 2d
    Implement Data Models & Unit Tests            :p4, 2026-10-22, 2d
    section Phase 3: Auth & Security
    Implement AuthService & Security Rules        :p5, 2026-10-24, 3d
```

1. **Priority 1 (P1): Provision Flutter SDK & Toolchain in System PATH**  
   *Target:* Enable `flutter analyze`, `flutter test`, and `flutter run -d chrome`.
2. **Priority 2 (P2): Initialize Git Repository & Commit Architectural Baseline**  
   *Target:* Secure clean revision history with `.gitignore` protecting secrets.
3. **Priority 3 (P3): Scaffold Flutter Web Application Structure & Route Tree**  
   *Target:* Create `pubspec.yaml`, `lib/main.dart`, and declarative routing with role-based navigation guards.
4. **Priority 4 (P4): Implement Core Data Models & Unit Test Serialization**  
   *Target:* Construct `UserModel`, `IncidentModel`, and `AdvisoryModel` with priority scoring logic and unit tests.
5. **Priority 5 (P5): Implement AuthService & Deploy Firestore/Storage Security Rules**  
   *Target:* Establish dual citizen/staff authentication and lock down database collections with zero-trust RBAC.
