# SUGID — Security Audit & Threat Modeling Report

> **Document Version:** 1.0.0  
> **Security Baseline:** OWASP Top 10 API / Firebase Security Standard  
> **Target System:** SUGID Disaster Incident Reporting & Dispatch System  

---

## 1. Executive Threat Summary

As an emergency public safety system handling real-time crisis reporting for Iloilo City, SUGID must maintain high confidentiality, integrity, and availability. Unauthorized incident modification could divert first responders away from real emergencies or induce panic through fraudulent disaster broadcasts.

This audit evaluates the architectural attack surface and provides enforceable mitigations across authentication, role-based authorization, database security rules, storage integrity, and abuse prevention.

---

## 2. Security Findings Matrix

| Finding ID | Vulnerability / Threat Area | Severity | Impact Surface | Remediation Status |
| :--- | :--- | :--- | :--- | :--- |
| **SEC-01** | Client-Side Role Spoofing (Privilege Escalation) | **CRITICAL** | Firestore Authorization | Remediated via Server-side Rule Blueprint |
| **SEC-02** | Unauthorized Incident Status/Priority Mutation | **CRITICAL** | Incident Lifecycle Integrity | Remediated via Status Transition Security Rules |
| **SEC-03** | Citizen PII & Contact Phone Exposure in Public Feeds | **HIGH** | Data Privacy & Harassment | Remediated via Collection Segregation |
| **SEC-04** | Cloud Storage Unvalidated Media Uploads | **HIGH** | Storage Cost & Malware Injection | Remediated via Storage Rules & MIME Validation |
| **SEC-05** | Phone OTP SMS Quota & Cost Exhaustion Attacks | **MEDIUM** | Telecom Costs & DoS | Remediated via App Check & Rate Limiting |
| **SEC-06** | Account Enumeration via Password Reset | **LOW** | Information Disclosure | Remediated via Generic User Feedback |
| **SEC-07** | Service Account Key Exposure in Source Control | **CRITICAL** | Total Project Compromise | Remediated via `.gitignore` & Secret Isolation |

---

## 3. In-Depth Vulnerability Analysis & Concrete Remediations

### Finding SEC-01: Client-Side Role Spoofing (Privilege Escalation)
- **Severity:** `CRITICAL`
- **Vulnerability Description:** If the application relies solely on frontend route guards or user-supplied role parameters in the client session, an attacker can modify their client token or send direct REST calls to Firestore claiming `role: 'admin'`.
- **Attack Vector:** An attacker opens developer tools, executes `db.collection('users').doc(myUid).update({role: 'admin'})`, and gains full administrative privileges.
- **Operational Impact:** Attackers could provision rogue accounts, delete real incidents, or issue fake disaster evacuation advisories.
- **Remediation:** Enforce strict field-level immutability in `firestore.rules`. Prevent users from creating or updating their own `role` field:
```javascript
match /users/{userId} {
  allow create: if request.auth != null 
                && request.auth.uid == userId 
                && request.resource.data.role == 'citizen';
                
  allow update: if request.auth != null 
                && request.auth.uid == userId 
                && request.resource.data.role == resource.data.role; // Cannot change role!
}
```

---

### Finding SEC-02: Unauthorized Incident Status & Priority Mutation
- **Severity:** `CRITICAL`
- **Vulnerability Description:** Malicious citizens or pranksters could submit an incident and then immediately transition its status to `Resolved` or `Rejected`, canceling emergency dispatch.
- **Attack Vector:** A user crafts a Firestore update payload modifying `status: 'Resolved'` on an active structural fire report.
- **Operational Impact:** Emergency responders never get dispatched, resulting in loss of life or property.
- **Remediation:** Disallow citizens from updating `status`, `priority`, or `assignedAgency`. Only users whose verified Firestore role is `'dispatcher'` or `'admin'` may execute triage transitions:
```javascript
match /incidents/{incidentId} {
  // Anyone authenticated can submit a pending incident
  allow create: if request.auth != null 
                && request.resource.data.status == 'Pending'
                && request.resource.data.reporterId == request.auth.uid;

  // Only dispatchers and admins can modify triage fields
  allow update: if request.auth != null 
                && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role in ['dispatcher', 'admin'];
}
```

---

### Finding SEC-03: Citizen PII & Contact Phone Exposure in Public Feeds
- **Severity:** `HIGH`
- **Vulnerability Description:** When incidents are displayed on the public awareness feed, exposing the reporting citizen's full name, phone number, and residential address violates the Philippine Data Privacy Act (RA 10173).
- **Attack Vector:** Scrapers harvest emergency callers' phone numbers for phishing, scam campaigns, or intimidation.
- **Remediation:** 
  1. The public incident query projection only fetches non-sensitive fields (`category`, `description`, `photoUrl`, `barangay`, `status`, `createdAt`).
  2. The `reporterPhone` and `reporterName` are restricted to views loaded by authenticated dispatchers.

---

### Finding SEC-04: Cloud Storage Unvalidated Media Uploads
- **Severity:** `HIGH`
- **Vulnerability Description:** If Cloud Storage rules allow arbitrary writes to `/incidents/{id}/*`, malicious actors can upload multi-gigabyte files (incurring extreme bandwidth costs) or HTML/SVG files with embedded cross-site scripting (XSS) payloads.
- **Remediation:** Enforce strict size and MIME type checking in `storage.rules`:
```javascript
rules_version = '2';
service firebase.storage {
  match /b/{bucket}/o {
    match /incidents/{incidentId}/{fileName} {
      allow read: if true; // Publicly accessible for emergency awareness
      allow write: if request.auth != null
                   && request.resource.size < 5 * 1024 * 1024 // 5 MB max
                   && request.resource.contentType.matches('image/(jpeg|png|webp)');
    }
  }
}
```

---

### Finding SEC-05: Phone OTP SMS Quota & Cost Exhaustion Attacks
- **Severity:** `MEDIUM`
- **Vulnerability Description:** Automated bots could invoke `sendPhoneOTP` repeatedly against premium rate or random numbers, causing severe financial charges on the Firebase Authentication SMS quota.
- **Remediation:**
  1. Enable **Firebase App Check** with reCAPTCHA v3 or Enterprise on Flutter Web.
  2. Implement client-side throttling (e.g. 60-second cooldown timer between OTP resends).
  3. Configure Firebase Auth daily SMS budget alerts in Google Cloud Console.

---

### Finding SEC-06: Service Account Key & Secret Isolation
- **Severity:** `CRITICAL`
- **Vulnerability Description:** A developer downloading `serviceAccountKey.json` (as observed in local download directories during the audit) might accidentally commit it into git.
- **Remediation:** Ensure `.gitignore` explicitly excludes all credential patterns:
```gitignore
# Firebase & GCP Secrets
serviceAccountKey.json
*firebase-adminsdk*.json
.env
.env.*
*.local
```
