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

### D-006 — Reference video to project template (2026-12-08)
The main workflow becomes: the user gives a finished reference edit (for example a JJ video) as MP4 plus their own clips, and the app builds an Alight Motion project that cuts the user's clips to the reference's beat and adds motion and effects in the same style. The user then finishes the edit in Alight Motion.

From the reference video, the app extracts only what it can measure on the device: beats and onsets from the audio, cut points, and large motion such as zoom pulses, shake and rotation. These map to operations that already passed an import test (cuts, keyframes, a small set of verified effects). The app does not guess which effects or parameters the creator used, and it never reuses the creator's footage.

This moves video reference analysis ahead of the chat interface. Exact replication of a reference edit stays out of scope.

Evidence so far: the XML export of Android 5.0.273.1028427 is plain XML (exp-001), and the generator's edits import and display correctly (exp-009 to exp-011).

## Open questions
1. What exact file/container format does the target Alight Motion version export? Answered for Android 5.0.273.1028427: Export > XML gives one plain UTF-8 XML file (exp-001). Export > Project Package uploads to the Alight Motion server and returns a link, so it is not used (exp-003).
2. Is it plain XML, compressed XML, or a container with assets? Plain XML; media is referenced, not embedded (exp-001, exp-005).
3. Which Alight Motion versions should MVP support? Current profile: Android 5.0.273.1028427 only.
4. Can both mobile platforms access/import/export the same project format?
5. Which transformations can safely preserve unknown structures?
6. Can a local model run acceptably on target phones, and is one even necessary?
7. Should the first workflow modify an existing project, create from templates, or both? Both: D-006 builds a new project from the user's clips and a reference's timing.

## Scope assumption
MVP focuses on understanding, modifying and generating Alight Motion project files. Reference video analysis (D-006) starts once the generator can create video layers, keyframes and a few verified effects. Exact replication of a reference edit is not a goal.
