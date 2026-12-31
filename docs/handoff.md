# Android engineering handoff

## Code map

- main.dart controls login, session restore, owner switching and reset. The entire navigator is keyed by repository identity. Passwords live only in the sign-in field and login request.
- api.dart sends JSON, multipart and authenticated binary requests. It disables redirects, enforces endpoint policy and exposes typed failures. A 401 pauses work and removes the secure session. There is no refresh token.
- model.dart wraps visits, reports and drafts. Input stays in raw text until validation. Only the section 7.1 allowlist goes over the wire. UTC calendar strings never go through a local timezone conversion. Audit instants are displayed in device time and the exact server string is retained for concurrency.
- vault.dart stores an AES-GCM encrypted SQLite record per API environment and engineer. The host and engineer are authenticated as associated data. Android secure storage holds the key and sessions. Writes serialize snapshots and replace a row transactionally. Each task/equipment pair has one local working copy, bound to its server report ID once created. Laravel enforces uniqueness of this pair.
- repository.dart runs foreground save and submission. demo.dart implements independent fictional data. planner.dart, visit.dart, editor.dart and documents.dart hold the screens. common.dart contains shared theme and controls.

## Recovery

Saved on device can include unfinished rows. Review validates, Sync draft requests a complete server save and Submit requires confirmation. Pending sync freezes the operation. The app never silently submits when connectivity returns. Retry from Drafts. Saving a new or updated report verifies the current task and author, reads the server version, and uses the stored timestamp. An uncertain write is adopted only when the complete normalized contents and permissions agree. Otherwise compare or keep the local copy. A confirmed submission uses one durable random key and the newly saved timestamp. A replay adopts the current server response. An edited returned version needs a fresh key.

Visit start reads before writing and refreshes on failure. File transfer is foreground only. A retry checks the document listing for matching metadata. An apparent match calls for manual verification. No upload is claimed until the POST succeeds. An interrupted picker session may require selecting the file again.

## Laravel alignment

The two supplied contracts differ at byte level but compare equal line by line. No material endpoint discrepancy found in the tested path. A historical assignment allows task visibility. Creation requires active assignment. Draft update and submission use authorship, report permissions and version state. Saving a correction leaves the report in RETURNED_FOR_CORRECTION until submission. The appointment can remain SCHEDULED after the request starts. One-sided bounds are allowed. The web editor screenshot's hint about both bounds is narrower than the server rule.

## Disposable integration

A clean copy of the supplied Laravel code and dependencies ran on 127.0.0.1 with a new SQLite database and the Laravel test seeder. No project environment file or existing database was copied. The actual React liveGateway was bundled independently and invoked with ephemeral session storage in Node. The mobile repository ran through the opt-in Flutter test. This exercised API clients without driving the web DOM.

1. Customer created a test visit. Operations acknowledged, scheduled and assigned CR-2026-00012 to a field engineer.
2. Mobile searched by description and date, started the visit, uploaded and downloaded a PNG byte for byte, created report 8, submitted, and replayed the same key. Submission count remained one.
3. Technical review returned it with a comment. Mobile loaded it, saved a correction and resubmitted. Replaying that key kept submission count at two.
4. Technical and final approvers approved separately. The customer retrieved CERT-2026-00003 and downloaded a 6,716-byte file with a PDF header.

To repeat with a new disposable instance, use a single equipment request with description "Disposable Flutter verification", scheduled today UTC. Set process environment LAB_REQUEST to its numeric ID, LAB_EMAIL and LAB_PASSWORD to the isolated assignee credentials, and LAB_CONFIRM to disposable-loopback. Run flutter test test/isolated_laravel_test.dart before and after a web return. The test writes only to loopback port 8000. It is skipped without opt-in. Clear the environment after testing.

## Limits

Debug prototype with the generated Android package ID. Configure a release identity and signing separately. Test on real hardware before field use. Encrypted snapshots rewrite the owner's cached data on save. Benchmark large histories and slow devices before rollout. Offline access relies on the last authenticated session until reconnection and device security. No automatic background sync, cross-device merge, report uploads, push, QR, Bluetooth or signatures. No clinical thresholds or certification claims.

## Device verification and evidence

Pixel_7_API_36 ran both debug APKs. The integration test closed and reopened encrypted SQLite, checked the restored values, checked separate scopes and resumed a pending demo submission. The final standard suite passed 14 tests with the disposable Laravel test opted out. That test passed separately in both submission cycles. Static analysis was clean.

- In airplane mode the demo preserved a partial -0. reading after force-stop. The conflict simulator displayed both versions and kept the local edit. Submission left the other device active.
- The live APK signed in to the disposable Laravel instance through 10.0.2.2. With airplane mode enabled, report 1 retained the incomplete text "6." through force-stop. Restoring the seeded 6.42 and confirming offline created pending work. Another stop and an in-place APK update preserved that intent. After reconnecting, the database still showed zero submissions until manual retry. Two taps produced one submitted report with submission_count 1. The app displayed the updated request and report. The lab server was then stopped and the demo APK left installed.
- The external review folder contains the before/after database projections, build and test logs, APK hashes and screenshots. Early recovery captures precede the final app-bar text and layout adjustments. The final task drawing no longer overlaps the asset details. New screenshots show the corrected title, keyboard and task view.
- No physical phone, real customer records, production deployment, manual React browser walkthrough or Android document-provider UI test. File transfer was verified at the API client level. Network loss during a specific POST and 422/401 handling were simulated in tests. Airplane-mode tests covered actual offline editing and queue recovery.
