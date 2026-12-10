# Panel Recommendation Tracker

## Project information

- Project: SUGID — A Mobile-Based Collaborative Incident Reporting and Triage Dashboard for the Iloilo City CDRRMO.
- Institution: Western Institute of Technology.
- Department: Information Technology.
- Researchers: Radiance Esteban, Ken Vincent Comoda, Joshua Rey Salinas, Gabriel Colud.

## Recommendation register

The available handwritten defense recommendations are transcribed conservatively. Unclear wording remains pending researcher confirmation and must not be treated as an approved exact quotation.

| ID | Panel recommendation | Interpretation | Required action | Status | Evidence / verification |
|---|---|---|---|---|---|
| PR-001 | Resource/spatial information or spatial functionality — exact handwriting: **Pending researcher confirmation.** | The panel may be requesting improved resource information, spatial information, mapping, or related spatial functionality. Scope is not confirmed. | Confirm the exact wording and intended feature with the researchers/panel; then identify affected screens, services, data, and acceptance criteria. | Not started | Relevant source files: pending confirmation. Required implementation: pending confirmation. Test procedure: pending confirmation. Actual test result: not run. Evidence or screenshot reference: none. Date verified: not applicable. |
| PR-002 | SMS integration or SMS reliability — exact handwriting: **Pending researcher confirmation.** | The panel may be requesting SMS integration, delivery reliability, or clarification of the existing OTP/SMS behavior. Scope is not confirmed. | Confirm whether the recommendation concerns Firebase Phone Authentication, app-level OTP, UniSMS, fallback messaging, or delivery reliability; document the approved target behavior before changing code. | Not started | Relevant source files: `lib/services/firebase_citizen_auth_service.dart`, `serve.js`, and related authentication UI, pending confirmation. Required implementation: pending confirmation. Test procedure: pending confirmation. Actual test result: not run. Evidence or screenshot reference: none. Date verified: not applicable. |
| PR-003 | Fix or improve the mobile UI. | The mobile layout, usability, or responsive behavior needs review and improvement. Exact screens and defects are not specified. | Confirm affected mobile screens and acceptance criteria; implement focused UI fixes without regressing desktop behavior. | Not started | Relevant source files: affected Flutter screens/widgets, pending confirmation. Required implementation: pending confirmation. Test procedure: mobile-width widget/manual review and regression tests. Actual test result: not run. Evidence or screenshot reference: none. Date verified: not applicable. |
| PR-004 | Multiple features were not working and needed fixing — exact affected features: **Pending researcher confirmation.** | A general finding indicates more than one feature required correction, but the features, reproduction steps, and severity are unknown. | Obtain the complete list of affected features and reproduction steps; create a separate action/evidence entry for each confirmed defect. | Not started | Relevant source files: pending feature confirmation. Required implementation: pending confirmation. Test procedure: reproduce each defect, apply a focused fix, and rerun regression coverage. Actual test result: not run. Evidence or screenshot reference: none. Date verified: not applicable. |

## Compliance statuses

Use only:

- Not started
- Under investigation
- In progress
- Implemented — pending verification
- Verified
- Deferred — with justification

No recommendation may be marked **Implemented — pending verification** or **Verified** without actual evidence.

## Verification requirements

For every recommendation, record all of the following in its register row or in a linked evidence record:

- Relevant source files.
- Required implementation.
- Test procedure.
- Actual test result.
- Evidence or screenshot reference.
- Date verified.

Until the researchers confirm the handwriting and scope, use `Pending researcher confirmation` rather than inventing wording or affected features.

## Final defense readiness

- [ ] All panel recommendations have been reviewed with the researchers.
- [ ] Uncertain handwritten transcriptions have been confirmed or explicitly documented as unresolved.
- [ ] Required changes preserve existing working functionality.
- [ ] Relevant regression tests pass, with actual commands and results recorded.
- [ ] Mobile and desktop interfaces have been checked.
- [ ] Firebase security boundaries and authorization rules are not weakened.
- [ ] Documentation matches the actual implementation.
- [ ] Deferred recommendations have written justifications.
- [ ] Evidence, screenshots, and verification dates are recorded for each completed recommendation.

