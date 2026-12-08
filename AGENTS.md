# Coding Agent Instructions

## Mission
Build a local-first Android/iOS application that inspects, understands, and safely generates Alight Motion project files using verified knowledge.

Read `PRD.md` and all documents in `docs/` before implementation.

## Non-negotiable rules
1. Never invent Alight Motion XML tags, attributes, effect identifiers, enum values, or parameter ranges.
2. Treat project files as untrusted input; parse defensively.
3. Never overwrite the original project by default. Work on a copy.
4. Preserve unknown nodes/attributes when safe. If safe round-tripping is impossible, refuse the edit and explain why.
5. Well-formed XML does not prove Alight Motion compatibility. Compatibility requires an import test in a specified app version.
6. Keep processing local. Do not add cloud APIs, telemetry uploads, or external LLM calls without an explicit product decision.
7. Prefer deterministic parsing, rules, validation, and templates before adding an LLM.
8. Keep platform-specific file access behind an interface.
9. Every discovered format rule needs a fixture, provenance, and confidence/status.
10. Do not bypass licensing, authentication, DRM, or access controls. Prefer user-created/exported samples.

## Workflow
1. Inspect the repository before changing it.
2. Propose a small plan and list files to change.
3. Build a minimal vertical slice.
4. Add tests for parsers, transformations, and validators.
5. Use minimal/anonymized fixtures; do not commit personal media.
6. Run formatter, static analysis, tests, and available platform builds.
7. Report changes, tests, limitations, and manual import tests still needed.

## Data handling
- Source project is immutable.
- Transformations are transactional.
- Store experiment metadata separately from raw fixtures.
- Do not log full project contents or sensitive paths.
- Ask before deleting or replacing user data.

## Definition of done
A feature needs tests, error handling, documentation, and a clear statement of supported Alight Motion versions/fixtures.
