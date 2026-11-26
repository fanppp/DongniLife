# PersonalIntelligence host integration

Approved in chat on 2026-11-26: integrate the HAR for Memory, recommendations and feedback. The identity verification backend is not yet available; absence of a verified subject must keep the runtime unavailable.

- Use a pinned, checked-in HAR through its public entry point. Keep platform storage, identity and cryptography in host adapters.
- The host session supplies a server-verified GroupUnionID, subject group, expiry and persistent HMAC key version. OpenID and login booleans are not subjects. No default or test identity is permitted in the application.
- All database work checks the current session before starting and before committing. Logout invalidates the session synchronously, clears recommendation caches and closes storage once outstanding work settles.
- Import existing collected events idempotently with stable source identity, content fingerprints and provenance. Updates retract the previous source; removals retract evidence and recommendations. Inferred records remain inferred.
- Retain meal, express and trip candidate generation, but use HAR evaluation, evidence validation, delivery, audit and feedback persistence. Keep the existing recommendation UI port.
- Expose HAR memory queries as a chat tool. Existing collection views remain projections of collected records.
- Verify missing identity, account changes, rollback, imports/retries/updates/deletions, recommendation feedback and cross-user isolation using actual core services and SQLite. Build the HAP. Document that real identity-provider acceptance is unavailable until the backend exists.
