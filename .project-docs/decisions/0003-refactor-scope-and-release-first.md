# 0003 — Refactor scope, and release before refactor
Status: accepted (user, 2026-12-23)

## Context
The CRITICAL and HIGH fixes are recorded as done (ADR 0001), so refactor Step 3 started. The measurements and options
are in `docs/designs/aura-refactor-concepts.md`. Version 1.1.0+60 was never uploaded to Play.

## Decision
- D1: targeted refactor; repositories only for tasks and prayer tracking. D2: no folder moves.
- D3: ship the current fixes to Play before any refactor code (new version, build above 60). This replaces the
  2026-11-08 choice to upload only after all planned edits.
- D4: native Kotlin (P5) comes last and is decided again after P4. D5: release logging stays as it is.
- D6: GitHub runs analyze and the Dart tests on every PR. The workflow file is tooling and still needs "approve B".

## Consequences
- The master spec `aura-refactor.md` may be written now; phase P0 code waits for the release.
- Each phase still needs its own "approve phase PN".
