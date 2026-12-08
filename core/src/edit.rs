//! Generator: applies only edits that passed an import test, to a copy of the project.
//!
//! Every edit changes the value of an attribute that already exists. Nothing is added or removed,
//! because adding elements has not been import-tested yet. `apply` is all-or-nothing: it edits a
//! clone, re-parses the result, and diffs it against the source to prove that only the targeted
//! attributes changed. Writing the bytes to a new file is the caller's job.

use crate::diff::{ChangeKind, diff};
use crate::{Document, Error};
use std::collections::HashSet;
use std::fmt;

#[derive(Debug, Clone, PartialEq)]
pub enum Edit {
    /// Root scene title. exp-009: imported and shown (L5).
    SetSceneTitle(String),
    /// Static rotation of a top-level shape layer that already has a `<rotation value>`.
    /// The value is in XML degrees: the UI shows the opposite sign (hyp-015).
    /// exp-009: -45 to -90 imported and shown as a 90 degree turn left (L5).
    SetShapeRotation { layer_id: String, xml_degrees: f64 },
}

#[derive(Debug, PartialEq)]
pub enum EditError {
    Parse(Error),
    NoEdits,
    /// The root is not a `<scene>` with a `title` attribute.
    NoSceneTitle,
    /// No top-level `<shape>` has this id. Layers inside groups are not supported yet.
    ShapeNotFound(String),
    /// The shape has no static `<rotation value>`; adding one has not been import-tested.
    NoStaticRotation(String),
    /// The rotation is animated with keyframes; editing keyframes has not been import-tested.
    RotationKeyframed(String),
    NotFinite,
    /// The output differs from the source in a way the edits do not explain. Internal bug guard.
    UnexpectedChange(String),
}

impl fmt::Display for EditError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            EditError::Parse(e) => write!(f, "cannot read source: {e}"),
            EditError::NoEdits => write!(f, "no edits given"),
            EditError::NoSceneTitle => write!(f, "root element is not a scene with a title"),
            EditError::ShapeNotFound(id) => write!(f, "no top-level shape layer with id {id}"),
            EditError::NoStaticRotation(id) => write!(
                f,
                "shape {id} has no rotation value to change; adding one is not import-tested yet"
            ),
            EditError::RotationKeyframed(id) => write!(
                f,
                "shape {id} has keyframed rotation; editing keyframes is not import-tested yet"
            ),
            EditError::NotFinite => write!(f, "rotation must be a finite number"),
            EditError::UnexpectedChange(c) => {
                write!(f, "refused: output has an unplanned change: {c}")
            }
        }
    }
}

impl std::error::Error for EditError {}

/// Apply `edits` to a copy of `source` and return the new file's bytes.
pub fn apply(source: &[u8], edits: &[Edit]) -> Result<Vec<u8>, EditError> {
    if edits.is_empty() {
        return Err(EditError::NoEdits);
    }
    let original = Document::parse(source).map_err(EditError::Parse)?;
    let mut doc = original.clone();
    let mut planned: HashSet<(String, &str)> = HashSet::new();

    for edit in edits {
        let (path, attr, value) = match edit {
            Edit::SetSceneTitle(title) => {
                let root = doc
                    .root()
                    .filter(|r| r.name() == "scene" && r.attr("title").is_some());
                let root = root.ok_or(EditError::NoSceneTitle)?;
                let path = crate::diff::keys(&[root]).remove(0);
                (path, "title", title.clone())
            }
            Edit::SetShapeRotation {
                layer_id,
                xml_degrees,
            } => {
                if !xml_degrees.is_finite() {
                    return Err(EditError::NotFinite);
                }
                let not_found = || EditError::ShapeNotFound(layer_id.clone());
                let root = doc.root().ok_or_else(not_found)?;
                let shape = root
                    .elements()
                    .find(|e| e.name() == "shape" && e.attr("id").as_deref() == Some(layer_id))
                    .ok_or_else(not_found)?;
                let rotation = shape.child("transform").and_then(|t| t.child("rotation"));
                let rotation =
                    rotation.ok_or_else(|| EditError::NoStaticRotation(layer_id.clone()))?;
                if rotation.child("kf").is_some() {
                    return Err(EditError::RotationKeyframed(layer_id.clone()));
                }
                if rotation.attr("value").is_none() {
                    return Err(EditError::NoStaticRotation(layer_id.clone()));
                }
                let root_key = crate::diff::keys(&[root]).remove(0);
                let path = format!("{root_key}/shape[id={layer_id}]/transform/rotation");
                // Exports write rotation with six decimals (exp-006, exp-009).
                (path, "value", format!("{xml_degrees:.6}"))
            }
        };
        let el = doc
            .find_mut(&path)
            .ok_or_else(|| EditError::UnexpectedChange(format!("lost {path}")))?;
        el.set_attr(attr, &value);
        planned.insert((path, attr));
    }

    let bytes = doc.to_bytes();
    let reread = Document::parse(&bytes).map_err(EditError::Parse)?;
    for change in diff(&original, &reread) {
        let explained = matches!(&change.kind, ChangeKind::AttrChanged { name, .. }
            if planned.contains(&(change.path.clone(), name.as_str())));
        if !explained {
            return Err(EditError::UnexpectedChange(format!(
                "{} {:?}",
                change.path, change.kind
            )));
        }
    }
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SRC: &str = "<?xml version='1.0' ?><!--\nExported: x\n-->\r\n<scene title=\"a\" fps=\"60\">\r\n  <shape id=\"1\" s=\".rect\">\r\n    <transform>\r\n      <location value=\"0,0,0\" />\r\n      <rotation value=\"-45.000000\" />\r\n    </transform>\r\n  </shape>\r\n  <shape id=\"2\"><transform><location value=\"0,0,0\" /></transform></shape>\r\n  <shape id=\"3\"><transform><rotation><kf t=\"0\" v=\"1\" /></rotation></transform></shape>\r\n</scene>";

    fn rot(id: &str, d: f64) -> Edit {
        Edit::SetShapeRotation {
            layer_id: id.into(),
            xml_degrees: d,
        }
    }

    #[test]
    fn changes_only_the_value_bytes() {
        let out = apply(
            SRC.as_bytes(),
            &[rot("1", -90.0), Edit::SetSceneTitle("b & <c>".into())],
        )
        .unwrap();
        let expected = SRC
            .replace("-45.000000", "-90.000000")
            .replace("title=\"a\"", "title=\"b &amp; &lt;c&gt;\"");
        assert_eq!(String::from_utf8(out).unwrap(), expected);
    }

    #[test]
    fn refuses_unvalidated_targets_and_changes_nothing() {
        let src = SRC.as_bytes();
        assert_eq!(apply(src, &[]), Err(EditError::NoEdits));
        assert_eq!(
            apply(src, &[rot("9", 1.0)]),
            Err(EditError::ShapeNotFound("9".into()))
        );
        assert_eq!(
            apply(src, &[rot("2", 1.0)]),
            Err(EditError::NoStaticRotation("2".into()))
        );
        assert_eq!(
            apply(src, &[rot("3", 1.0)]),
            Err(EditError::RotationKeyframed("3".into()))
        );
        assert_eq!(apply(src, &[rot("1", f64::NAN)]), Err(EditError::NotFinite));
        // One bad edit refuses the whole batch.
        assert_eq!(
            apply(src, &[rot("1", 10.0), rot("2", 1.0)]),
            Err(EditError::NoStaticRotation("2".into()))
        );
        assert_eq!(
            apply(b"<other title=\"x\" />", &[Edit::SetSceneTitle("y".into())]),
            Err(EditError::NoSceneTitle)
        );
    }

    #[test]
    fn set_attr_keeps_quotes_and_trailing_space() {
        let mut doc = Document::parse(b"<a  x='1'   y=\"2\" />").unwrap();
        let el = doc.find_mut("a").unwrap();
        assert!(el.set_attr("x", "3"));
        assert!(!el.set_attr("z", "3"));
        assert_eq!(doc.to_bytes(), b"<a  x='3'   y=\"2\" />".to_vec());
    }
}
