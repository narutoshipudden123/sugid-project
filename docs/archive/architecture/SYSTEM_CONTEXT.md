# SUGID — System Context & Requirements Document

> **Document Version:** 1.0.0  
> **Classification:** Project Architecture Baseline & Requirements Specification  
> **Target Region:** Iloilo City, Western Visayas, Philippines  
> **Status:** Architecture Baseline Established; Workspace Audit Recorded  

---

## 1. Executive Summary

**SUGID** (*Hiligaynon: "to tell, report, or recount"*) is an emergency incident reporting, spatial monitoring, prioritization, and dispatch coordination system tailored for **Iloilo City, Philippines**.

Historically, emergency response reporting across Philippine local government units (LGUs) has suffered from fragmented communication channels: frantic telephone calls, disconnected SMS messages, unverified Facebook group postings, and scattered radio chatter. These channels lead to critical bottlenecks:
- Inaccurate or ambiguous incident locations without geographic coordinates.
- Lack of photographic evidence, hindering rapid damage assessment and resource triage.
- Duplicate and conflicting calls that overwhelm dispatch centers during major disasters (e.g., tropical typhoons, storm surges, major urban fires).
- Zero transparency for citizens regarding whether their emergency call has been acknowledged, verified, or dispatched.

SUGID resolves these bottlenecks by providing a unified, real-time, digital command-and-reporting pipeline connecting **Citizens**, **First Responders / Dispatchers (CDRRMO, BFP, PNP, ICER)**, and **LGU Administrators**.

---

## 2. Core Objectives & System Purpose

| Objective | Target Audience | Concrete Mechanism |
| :--- | :--- | :--- |
| **Structured Citizen Reporting** | Citizens of Iloilo City | Multi-category mobile-first web interface capturing category, description, photo evidence, and high-accuracy GPS coordinates. |
| **Incident Triage & Prioritization** | Dispatchers / CDRRMO | Automated algorithmic priority scoring (e.g. Fire & Severe Flood defaulted to High priority) combined with manual operator verification. |
| **Centralized Spatial Dispatch** | Emergency Operations Center (EOC) | Interactive live incident map displaying verified reports with responder agency assignment and real-time status transitions. |
| **Public Safety & Disaster Advisories** | General Public & Barangays | Official administrative emergency broadcasts, evacuation notices, and typhoon warnings filtered by district or barangay. |
| **Data Protection & Zero-Trust Security** | All Stakeholders | Granular Role-Based Access Control (RBAC), Firestore security rules, sanitized citizen PII, and strict audit logging. |

---

## 3. Stakeholder Roles & Persona Specifications

### 3.1 Citizen (`role: citizen`)
- **Profile:** Residents, workers, and visitors within the 180 barangays of Iloilo City.
- **Intended Capabilities:**
  - Submit emergency reports with photo, GPS pin, category, and situational description.
  - View real-time public incident awareness feeds (with citizen PII scrubbed).
  - Track their personal report lifecycle (`Pending` &rarr; `Verified` &rarr; `Dispatched` &rarr; `In Progress` &rarr; `Resolved`).
  - Access one-tap directory of Iloilo City emergency hotlines (CDRRMO, BFP, PNP, Red Cross, ICER).
  - Maintain personal profile with emergency contact numbers and residential barangay.
- **Security Boundaries:** Must NEVER access dispatcher triage consoles, administrative dashboards, other users' private contact details, or alter any incident status or priority flags.

### 3.2 Dispatcher / LGU Staff (`role: dispatcher`)
- **Profile:** Operators at the Iloilo City Disaster Risk Reduction and Management Office (CDRRMO) and emergency operation centers.
- **Intended Capabilities:**
  - Real-time incident intake queue with audio/visual alerts for new incoming reports.
  - Interactive spatial map displaying live incidents with clustering and status color-coding.
  - Incident verification workflow: evaluate photographic evidence, confirm coordinates, and adjust priority (`Standard`, `High`, `Urgent`).
  - Dispatch coordination: assign primary responding agency (e.g., Bureau of Fire Protection for fires; ICER/EMS for vehicular trauma).
  - Real-time status lifecycle management with dispatcher timestamp and resolution notes.
- **Security Boundaries:** Restrained to operational incident handling; cannot create administrator accounts or alter core system security configurations.

### 3.3 Administrator (`role: admin`)
- **Profile:** LGU Executive Management, IT Administrators, and CDRRMO Leadership.
- **Intended Capabilities:**
  - Manage authorized personnel accounts and role assignments (`dispatcher`, `admin`).
  - Issue, broadcast, edit, and deactivate official Public Safety Advisories.
  - Review operational analytics (response times, incident density heatmaps by district/barangay, agency workload).
  - Audit operational logs and monitor platform integrity.
- **Security Boundaries:** Enforced strictly via backend database rules and verified credentials, not purely cosmetic client-side routing.

---

## 4. End-to-End Operational Workflows

### 4.1 Citizen Incident Submission Flow
```mermaid
sequenceDiagram
    autonumber
    actor C as Citizen
    participant App as SUGID Flutter Web
    participant Auth as Firebase Auth
    participant Store as Firebase Storage
    participant DB as Cloud Firestore
    participant EOC as Dispatcher Console

    C->>App: Opens SUGID /report
    App->>Auth: Verify user session (UID)
    C->>App: Selects Category (Fire, Flood, Accident, Hazard)
    C->>App: Inputs Description & captures GPS / Pin
    C->>App: Attaches Incident Photo
    App->>App: Validate MIME type, size (<5MB), required fields
    App->>Store: Upload photo to /incidents/{incidentId}/evidence.jpg
    Store-->>App: Return download URL
    App->>DB: Write document to /incidents/{id} (status: Pending, priority: auto-calculated)
    DB-->>App: Acknowledge write
    App-->>C: Display Success confirmation & tracking link
    DB--)EOC: Real-time Snapshot fires in Dispatcher Queue
```

### 4.2 Incident Triage, Dispatch, & Lifecycle Flow
```mermaid
stateDiagram-v2
    [*] --> Pending: Citizen submits report
    Pending --> Verified: Dispatcher reviews evidence & confirms incident
    Pending --> Rejected: Spam, duplicate, or unverified report
    Verified --> Dispatched: Assigned to responding agency (BFP, PNP, ICER)
    Dispatched --> InProgress: Responders on scene
    InProgress --> Resolved: Emergency neutralized & resolution notes logged
    Resolved --> [*]
    Rejected --> [*]
```

---

## 5. Empirical Workspace Audit & Environmental Baseline

An exhaustive audit of the physical environment and workspace was performed on **October 19, 2026**:

| Item Checked | Inspection Command / Path | Empirical Result | Status |
| :--- | :--- | :--- | :--- |
| **Workspace Directory** | `c:\Users\TO GOD BE THE GLORY\Desktop\adiance web` | Directory exists, initial content was 0 files | Clean Directory |
| **Version Control** | `git status` | `fatal: not a git repository` | Uninitialized |
| **Flutter CLI** | `flutter --version` / `flutter analyze` | `CommandNotFoundException` | SDK not in PATH |
| **Dart CLI** | `dart --version` | `CommandNotFoundException` | SDK not in PATH |
| **Firebase CLI** | `npm list -g firebase-tools` | `firebase-tools@15.29.0` installed globally | Installed |
| **Node.js Environment** | `npm --version` | `npm@11.1.0` installed | Installed |
| **Local System Search** | Full search on `C:\Users\TO GOD BE THE GLORY` | No pre-existing Flutter `.dart` codebase present | Baseline Specification Required |

### Source of Truth Classification Matrix

To adhere strictly to architectural rigor without fabricating code or results, all elements across this documentation suite are labeled with one of the following classifications:

- **`[CONFIRMED IN REPO]`**: Empirically verified to exist in the local filesystem.
- **`[INTENDED SPECIFICATION]`**: Required architecture and operational design defined by the system specification.
- **`[ENVIRONMENT BLOCKER]`**: Toolchain or environment prerequisite requiring operator action (e.g., Flutter SDK PATH).
- **`[ARCHITECTURAL GAP]`**: Essential feature identified as missing or requiring initial implementation.
