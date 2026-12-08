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
    /// Root scene title. exp-009 (L5).
    SetSceneTitle(String),
    /// Static rotation in XML degrees; the UI shows the opposite sign (hyp-015). exp-009 (L5).
    SetShapeRotation { layer_id: String, xml_degrees: f64 },
    /// Static canvas position in XML coordinates; z is kept as written. exp-010 (L5).
    SetShapeLocation { layer_id: String, x: f64, y: f64 },
    /// Static opacity from 0 to 1. exp-010 (L5).
    SetShapeOpacity { layer_id: String, opacity: f64 },
    /// Opaque fill color 0xRRGGBB of a color-filled shape, written as `#ffrrggbb`. exp-010 (L5).
    SetShapeFillColor { layer_id: String, rgb: u32 },
    /// Static scale multipliers, both above 0. exp-010 (L5).
    SetShapeScale { layer_id: String, x: f64, y: f64 },
    /// Static skew in radians. exp-010 (L5).
    SetShapeSkew { layer_id: String, x: f64, y: f64 },
}

/// Every edit targets a top-level `<shape>` (or the root scene) and an element that already has a
/// static `value`. Missing elements, keyframed values and layers inside groups are refused.
#[derive(Debug, PartialEq)]
pub enum EditError {
    Parse(Error),
    NoEdits,
    /// The root is not a `<scene>` with a `title` attribute.
    NoSceneTitle,
    /// No top-level `<shape>` has this id. Layers inside groups are not supported yet.
    ShapeNotFound(String),
    /// The element or its `value` is missing; adding one has not been import-tested.
    NoStaticValue {
        layer_id: String,
        element: &'static str,
    },
    /// The value is animated with keyframes; editing keyframes has not been import-tested.
    Keyframed {
        layer_id: String,
        element: &'static str,
    },
    /// Fill color edits are only tested on shapes with `fillType="color"`.
    NotColorFill(String),
    /// The existing value does not have the format seen in exports.
    UnexpectedFormat {
        layer_id: String,
        element: &'static str,
    },
    /// A number outside the tested range (or not finite).
    OutOfRange {
        what: &'static str,
        value: String,
    },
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
            EditError::NoStaticValue { layer_id, element } => write!(
                f,
                "shape {layer_id} has no {element} value to change; adding one is not import-tested yet"
            ),
            EditError::Keyframed { layer_id, element } => write!(
                f,
                "shape {layer_id} has keyframed {element}; editing keyframes is not import-tested yet"
            ),
            EditError::NotColorFill(id) => write!(
                f,
                "shape {id} is not color-filled; fill color edits are only tested on color fills"
            ),
            EditError::UnexpectedFormat { layer_id, element } => {
                write!(
                    f,
                    "shape {layer_id} has a {element} value in an unknown format"
                )
            }
            EditError::OutOfRange { what, value } => {
                write!(f, "{what} {value} is outside the import-tested range")
            }
            EditError::UnexpectedChange(c) => {
                write!(f, "refused: output has an unplanned change: {c}")
            }
        }
    }
}

impl std::error::Error for EditError {}

/// Exports write numbers with six decimals (exp-001 to exp-010).
fn num(what: &'static str, v: f64, ok: impl Fn(f64) -> bool) -> Result<String, EditError> {
    if v.is_finite() && ok(v) {
        Ok(format!("{v:.6}"))
    } else {
        Err(EditError::OutOfRange {
            what,
            value: v.to_string(),
        })
    }
}

/// Path and current value of `<shape id=layer_id>/<elements...>`, which must hold a static value.
fn target(
    doc: &Document,
    layer_id: &str,
    elements: &[&'static str],
) -> Result<(String, String), EditError> {
    let not_found = || EditError::ShapeNotFound(layer_id.to_owned());
    let root = doc.root().ok_or_else(not_found)?;
    let mut el = root
        .elements()
        .find(|e| e.name() == "shape" && e.attr("id").as_deref() == Some(layer_id))
        .ok_or_else(not_found)?;
    let element = elements[elements.len() - 1];
    for name in elements {
        el = el.child(name).ok_or_else(|| EditError::NoStaticValue {
            layer_id: layer_id.to_owned(),
            element,
        })?;
    }
    if el.child("kf").is_some() {
        return Err(EditError::Keyframed {
            layer_id: layer_id.to_owned(),
            element,
        });
    }
    let value = el.attr("value").ok_or_else(|| EditError::NoStaticValue {
        layer_id: layer_id.to_owned(),
        element,
    })?;
    let root_key = crate::diff::keys(&[root]).remove(0);
    Ok((
        format!("{root_key}/shape[id={layer_id}]/{}", elements.join("/")),
        value,
    ))
}

/// Apply `edits` to a copy of `source` and return the new file's bytes.
pub fn apply(source: &[u8], edits: &[Edit]) -> Result<Vec<u8>, EditError> {
    if edits.is_empty() {
        return Err(EditError::NoEdits);
    }
    let original = Document::parse(source).map_err(EditError::Parse)?;
    let mut doc = original.clone();
    let mut planned: HashSet<(String, &str)> = HashSet::new();
    let any = |_| true;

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
                let value = num("rotation", *xml_degrees, any)?;
                let (path, _) = target(&doc, layer_id, &["transform", "rotation"])?;
                (path, "value", value)
            }
            Edit::SetShapeLocation { layer_id, x, y } => {
                let (x, y) = (num("location x", *x, any)?, num("location y", *y, any)?);
                let (path, old) = target(&doc, layer_id, &["transform", "location"])?;
                let parts: Vec<&str> = old.split(',').collect();
                let [_, _, z] = parts.as_slice() else {
                    return Err(EditError::UnexpectedFormat {
                        layer_id: layer_id.clone(),
                        element: "location",
                    });
                };
                (path, "value", format!("{x},{y},{z}"))
            }
            Edit::SetShapeOpacity { layer_id, opacity } => {
                let value = num("opacity", *opacity, |v| (0.0..=1.0).contains(&v))?;
                let (path, _) = target(&doc, layer_id, &["transform", "opacity"])?;
                (path, "value", value)
            }
            Edit::SetShapeFillColor { layer_id, rgb } => {
                if *rgb > 0xff_ffff {
                    return Err(EditError::OutOfRange {
                        what: "rgb",
                        value: format!("{rgb:#x}"),
                    });
                }
                let (path, _) = target(&doc, layer_id, &["fillColor"])?;
                let shape = doc.root().and_then(|r| {
                    r.elements()
                        .find(|e| e.name() == "shape" && e.attr("id").as_deref() == Some(layer_id))
                });
                if shape.and_then(|s| s.attr("fillType")).as_deref() != Some("color") {
                    return Err(EditError::NotColorFill(layer_id.clone()));
                }
                (path, "value", format!("#ff{rgb:06x}"))
            }
            Edit::SetShapeScale { layer_id, x, y } => {
                let positive = |v: f64| v > 0.0;
                let value = format!(
                    "{},{}",
                    num("scale x", *x, positive)?,
                    num("scale y", *y, positive)?
                );
                let (path, _) = target(&doc, layer_id, &["transform", "scale"])?;
                (path, "value", value)
            }
            Edit::SetShapeSkew { layer_id, x, y } => {
                let value = format!("{},{}", num("skew x", *x, any)?, num("skew y", *y, any)?);
                let (path, _) = target(&doc, layer_id, &["transform", "skew"])?;
                (path, "value", value)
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
            Err(EditError::NoStaticValue {
                layer_id: "2".into(),
                element: "rotation"
            })
        );
        assert_eq!(
            apply(src, &[rot("3", 1.0)]),
            Err(EditError::Keyframed {
                layer_id: "3".into(),
                element: "rotation"
            })
        );
        assert!(matches!(
            apply(src, &[rot("1", f64::NAN)]),
            Err(EditError::OutOfRange { .. })
        ));
        // One bad edit refuses the whole batch.
        assert_eq!(
            apply(src, &[rot("1", 10.0), rot("2", 1.0)]),
            Err(EditError::NoStaticValue {
                layer_id: "2".into(),
                element: "rotation"
            })
        );
        assert_eq!(
            apply(b"<other title=\"x\" />", &[Edit::SetSceneTitle("y".into())]),
            Err(EditError::NoSceneTitle)
        );
    }

    #[test]
    fn exp010_edits_check_ranges_and_targets() {
        let src = SRC.as_bytes();
        let id = || "1".to_string();
        let out = apply(
            src,
            &[Edit::SetShapeLocation {
                layer_id: id(),
                x: 1.5,
                y: -2.0,
            }],
        )
        .unwrap();
        assert!(
            String::from_utf8(out)
                .unwrap()
                .contains("<location value=\"1.500000,-2.000000,0\" />")
        );
        let err = |e: Edit| apply(src, &[e]).unwrap_err();
        assert!(matches!(
            err(Edit::SetShapeOpacity {
                layer_id: id(),
                opacity: 1.2
            }),
            EditError::OutOfRange { .. }
        ));
        assert!(matches!(
            err(Edit::SetShapeScale {
                layer_id: id(),
                x: -1.0,
                y: 1.0
            }),
            EditError::OutOfRange { .. }
        ));
        assert!(matches!(
            err(Edit::SetShapeFillColor {
                layer_id: id(),
                rgb: 0x1_000000
            }),
            EditError::OutOfRange { .. }
        ));
        assert_eq!(
            err(Edit::SetShapeOpacity {
                layer_id: id(),
                opacity: 0.5
            }),
            EditError::NoStaticValue {
                layer_id: id(),
                element: "opacity"
            }
        );
        let fill = br##"<scene title="t"><shape id="1" fillType="media"><fillColor value="#ff000000" /></shape></scene>"##;
        assert_eq!(
            apply(
                fill,
                &[Edit::SetShapeFillColor {
                    layer_id: id(),
                    rgb: 0xff
                }]
            )
            .unwrap_err(),
            EditError::NotColorFill(id())
        );
        let loc = br#"<scene><shape id="1"><transform><location value="1,2" /></transform></shape></scene>"#;
        assert_eq!(
            apply(
                loc,
                &[Edit::SetShapeLocation {
                    layer_id: id(),
                    x: 0.0,
                    y: 0.0
                }]
            )
            .unwrap_err(),
            EditError::UnexpectedFormat {
                layer_id: id(),
                element: "location"
            }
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
