# am_core

Rust library that reads Alight Motion XML project exports. It does not edit or generate projects yet.

Supported format profile: Android 5.0.273.1028427, XML export (Your Projects > ⋮ > Export > XML). Evidence is in `fixtures/experiments/exp-001` to `exp-006`. Other versions and the iOS app are untested. A file that parses here has only reached validation level L1/L2; it says nothing about whether Alight Motion will import it.

## What it does

`Document::parse` reads a file into a tree and keeps every byte of it: the header comment, mixed CRLF/LF line endings, attribute order and quoting, and elements it does not recognize. `Document::to_bytes` writes the same bytes back.

The parser rejects:

- files over 20 MB
- any DOCTYPE (this blocks external entities and entity expansion attacks)
- nesting deeper than 64 elements
- more than 1,000,000 nodes
- malformed XML, unclosed elements, or a file with no root element

`inspect::inspect` returns the scene settings, every layer (including layers inside groups), each layer's effect ids and which values are keyframed. Element names that do not appear in our evidence are counted in `unknown_elements`; nothing is guessed about them. Attribute values are returned as strings, exactly as written.

`diff::diff` compares two exports structurally. Child elements are matched by `id` (layers, effects), by `name` (properties), or by tag, so a moved layer shows up as an order change and not as a pile of edits. Changes that happen on every export (the `Exported:` line in the header comment, `scene@modifiedTime`, `media@infoUpdated`) are still reported, flagged volatile with the experiment that showed it. Two projects created separately have different layer ids, so their layers show as removed and added.

```sh
cargo run --bin am-diff -- BEFORE.xml AFTER.xml
```

`edit::apply` is the generator. It only offers edits that passed an import test in Alight Motion:

- `SetSceneTitle`: the root scene title (exp-009).
- `SetShapeRotation`: static rotation in XML degrees. The app UI shows the opposite sign (exp-009).
- `SetShapeLocation`: static x and y; z is kept as written (exp-010).
- `SetShapeOpacity`: static opacity, 0 to 1 (exp-010).
- `SetShapeFillColor`: opaque RGB fill of a color-filled shape, written as `#ffrrggbb` (exp-010).
- `SetShapeScale`: static scale multipliers above 0 (exp-010).
- `SetShapeSkew`: static skew in radians (exp-010).

All of them target top-level shape layers only. When a shape's `<transform>` lacks a rotation, opacity, scale or skew, the generator adds it in the order the app writes (location, pivot, scale, skew, rotation, opacity) with the same indent and line endings as its siblings (exp-011). Location and fill color must already exist. It refuses anything else with a reason, for example a shape with no `<transform>`, a keyframed value, a value outside the tested range, or a layer inside a group. It edits a copy, re-parses the result and diffs it against the source; if anything other than the planned values changed, it refuses. Only the edited values and added lines change.

```sh
cargo run --bin am-edit -- SOURCE.xml OUT.xml --title "New title" --rotation LAYER_ID -90 --fill LAYER_ID 0000ff
```

`am-edit` will not write to a file that already exists, so it cannot overwrite the source or an earlier output.

## Tests

```sh
cargo test
```

The tests round-trip every file in `fixtures/anonymized/` byte for byte and check inspector output against known samples. A second test does the same for `fixtures/raw/` when it exists on the machine; those files are not committed.
