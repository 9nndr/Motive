# Knowledge Base Schema

These JSON examples describe app metadata, not native Alight Motion project XML. Unknown native identifiers must remain unknown until verified.

## Effect record
```json
{
  "id": "effect.example",
  "display_name": "Observed UI effect name",
  "category": "visual",
  "app": "Alight Motion",
  "app_version_profiles": [],
  "native_identifiers": [],
  "parameters": [],
  "layer_compatibility": [],
  "dependencies": [],
  "evidence": [],
  "status": "unverified",
  "confidence": 0.0
}
```

## Parameter record
```json
{
  "id": "parameter.example",
  "name": "Observed parameter name",
  "native_name": null,
  "value_type": "unknown",
  "default": null,
  "observed_min": null,
  "observed_max": null,
  "unit": null,
  "evidence": [],
  "status": "unverified"
}
```

## Preset record
```json
{
  "id": "preset.example",
  "name": "Example Preset",
  "description": "",
  "operations": [],
  "compatible_app_versions": [],
  "required_assets": [],
  "evidence": [],
  "status": "unverified"
}
```

## Experiment record
```json
{
  "id": "experiment-001",
  "app_version": "exact-version",
  "device": "device-context",
  "input_hash": "sha256:...",
  "output_hash": "sha256:...",
  "steps": [],
  "observations": [],
  "diff_reference": "",
  "visual_evidence": [],
  "validation_level": 0,
  "confidence": "unverified"
}
```

## Status values
- `unverified`
- `observed`
- `reproduced`
- `import_validated`
- `visually_validated`
- `deprecated`

Every knowledge record should include provenance and app version. Never fabricate native identifiers, parameter ranges, or compatibility claims.
