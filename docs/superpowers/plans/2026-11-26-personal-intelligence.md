# PersonalIntelligence Implementation Plan

> **For agentic workers:** Execute inline with superpowers:executing-plans, using test-driven-development and verification-before-completion.

**Goal:** Connect the current app to PersonalIntelligence Memory, recommendation and Feedback services on a feature branch.

**Architecture:** A session-scoped runtime owns the core services and a guarded SQL database. Harmony adapters provide RDB and persistent keys. Composition-root adapters connect data refresh, chat memory queries and the existing recommendation port.

**Tech Stack:** HarmonyOS ArkTS, PersonalIntelligence HAR, Harmony RDB, HMAC-SHA256, Node SQLite integration tests.

**Spec:** `docs/superpowers/specs/2026-11-26-personal-intelligence-design.md`

## Global constraints

- No runtime without a server-verified subject; backend is currently unavailable.
- Use only HAR public exports. Never log identity or key material.
- No changes to master and no automatic merge.

## Tasks

1. [x] Pin `entry/libs/personal_intelligence_core-1.0.2.har` and add its package dependency. Add a Node loader mapping the public core entry to the matching upstream source for integration verification. Record the source/artifact checksums.
2. [x] Add failing tests in `tools/test_personal_intelligence.mjs` for missing identity, session change during transaction, isolation and cache invalidation. Implement `intelligence/IntelligenceSession.ets` and guarded database lifetime; run the tests.
3. [x] Test idempotent source import, updated/deleted source retraction and real core Memory query. Implement `IntelligenceMemory.ets`, mapping and reconciliation through public bootstrap services. Run SQLite integration tests after each behavior.
4. [x] Test evaluate/deliver/feedback via real core, rejecting foreign-user IDs and suppressing rejected candidates. Implement `IntelligenceRecommendations.ets` and preserve meal/express/trip generation in a port adapter.
5. [x] Implement `HarmonyIntelligenceRuntime.ets` for RDB, persistent HMAC keys and unconfigured identity-provider state. Wire data refresh and chat query tool through `MainCompositionRoot.ets` without page-owned runtime dependencies.
6. [x] Run new integration tests, existing contract/architecture checks and a DevEco HAP build. Review imports, stale sessions, transaction rollback and failure cleanup. Update README with setup, artifact provenance, verification results and the remaining backend prerequisite.
