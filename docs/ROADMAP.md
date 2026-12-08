# Development Roadmap

## Phase 0 — Setup
- Flutter app shell for Android/iOS.
- Rust core and FFI proof of concept.
- Fixture directory and experiment log format.
- Import/export proof of concept.

Exit: import one user-exported sample on both platforms, preserve source, create working copy, record app version/hash.

## Phase 1 — Format discovery and parser
- Baseline sample set.
- File/container detection.
- Defensive parser for confirmed format.
- Internal representation for known nodes.
- Unknown-node preservation strategy.
- Structural diff.

Exit: tests pass on anonymized fixtures; unknown structures are not silently discarded; round-trip behavior documented.

## Phase 2 — Knowledge base
- Effect/parameter records.
- Keyframe/easing records.
- Experiment provenance.
- Search and detail screens.

Exit: a small set of effects/keyframe behaviors reproduced and documented with evidence.

## Phase 3 — Safe generation
- EditPlan schema.
- Transformation engine.
- Validator.
- Export new file.
- Manual compatibility checklist.

Exit: at least one verified transformation imports into target Alight Motion version; source remains untouched.

## Phase 4 — Local instruction interface
- Chat-like UI.
- Rule-based intent parser first.
- Knowledge retrieval.
- EditPlan preview and approval.
- Optional evaluation of small local LLM.

Exit: supported requests produce deterministic plans; unsupported requests are rejected; no external API calls.

## Phase 5 — Advanced
- Preset composition.
- More effects/transitions.
- Optional local model.
- Video reference analysis as a separate subsystem.
- Other editor formats via independent adapters.

Do not start Phase 5 until project generation and compatibility are reliable.
