# Technical Architecture

## High-level design

```text
Flutter Mobile UI (Android/iOS)
  ├── Import / Export
  ├── Project Inspector
  ├── XML Diff Viewer
  ├── Knowledge Browser
  └── Edit Plan Review
          |
Dart Application Layer
  ├── Use Cases
  ├── Knowledge Retrieval
  └── Workflow Orchestration
          |
Rust Core (FFI)
  ├── Defensive Parser
  ├── Internal Project Model
  ├── Diff Engine
  ├── Transformation Engine
  ├── Validator
  └── Serializer
          |
Local Storage
  ├── SQLite metadata/index
  ├── JSON knowledge records
  ├── XML examples/templates
  └── User project copies
```

## Recommended stack
- Flutter: shared Android/iOS UI.
- Rust: parser, diff, transformation, validation core.
- SQLite: metadata, experiment records, and searchable knowledge index.
- JSON + XML fixtures: transparent, inspectable knowledge records.
- Optional local model: evaluate only after deterministic pipeline exists and test on real target phones.

A local LLM is not required for the first milestone. Local intelligence can initially be deterministic parsing, retrieval, rules, and templates.

## Internal representation
Do not let UI or AI manipulate raw XML strings directly. Parse into a version-aware internal representation with conceptual entities:
- ProjectDocument
- Composition
- Layer
- MediaReference
- EffectInstance
- Parameter
- Keyframe
- EasingCurve
- AssetReference
- UnknownNode

This is a conceptual model, not a claim about native XML tags. Map fields only after evidence from fixtures. Preserve unknown structures during safe round trips.

## Edit pipeline
```text
User instruction
 -> Intent parser / optional local model
 -> Structured EditPlan
 -> Knowledge retrieval
 -> Capability + compatibility checks
 -> User preview/approval
 -> Transformation engine
 -> Validator
 -> New project file
 -> Manual import test in Alight Motion
```

Example app-level EditPlan (not native Alight Motion XML):
```json
{
  "operations": [
    {
      "operation": "add_effect",
      "target_layer": "inspected-layer-id",
      "effect_knowledge_id": "verified-effect-id",
      "parameters": {},
      "requires_review": true
    }
  ]
}
```

The plan must reference known knowledge IDs. Unsupported effects or parameters must be rejected clearly.

## Mobile considerations
- Android: use Storage Access Framework/document picker.
- iOS: use document picker and security-scoped access as required.
- Run parsing/generation away from UI thread.
- Rust core must not assume unrestricted file paths.
- Consider app bundle size and memory before bundling a model.
- Test on physical devices.

## Security
- Disable external entity resolution and defend against XML entity expansion.
- Apply file size, nesting depth, and processing limits.
- Do not execute scripts or embedded payloads.
- Validate asset references and prevent path traversal.
- Write output atomically to a new file.
