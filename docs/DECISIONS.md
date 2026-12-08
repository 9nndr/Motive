# Decisions and Open Questions

## Current decisions

### D-001 — Mobile-first
Android and iOS are the target platforms; no desktop-first product.

### D-002 — Local-first
No external LLM/API in the MVP. Core processing and knowledge stay on-device.

### D-003 — Deterministic engine first
Start with parser, structured knowledge, rules, and templates. Evaluate a local LLM only if natural-language understanding requires it.

### D-004 — Flutter + Rust candidate stack
Flutter for shared UI; Rust for parsing/transformation core. Validate FFI/build complexity with a prototype before committing fully.

### D-005 — Black-box discovery
Start with user-created/exported samples and one-variable experiments.

## Open questions
1. What exact file/container format does the target Alight Motion version export?
2. Is it plain XML, compressed XML, or a container with assets?
3. Which Alight Motion versions should MVP support?
4. Can both mobile platforms access/import/export the same project format?
5. Which transformations can safely preserve unknown structures?
6. Can a local model run acceptably on target phones, and is one even necessary?
7. Should the first workflow modify an existing project, create from templates, or both?

## Scope assumption
MVP focuses on understanding and modifying Alight Motion project files. Automatic replication from a finished reference video is deferred until parsing, generation, and import compatibility are proven.
