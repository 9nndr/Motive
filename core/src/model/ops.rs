//! Edits to a scene, with undo and redo. An [`Op`] is plain data, so the app can send it as
//! JSON (`{"op": "set_value", "path": [12], "prop": "opacity", "value": [0.5]}`).
//!
//! A `path` names a layer: the ids of the groups that hold it, then its own id.
//! Keyframe times (`at`) are fractions of the layer's duration, as in the file.

use super::eval::Lerp;
use super::*;
use serde::Deserialize;
use serde_json::{Value, json};

/// The animatable layer values an [`Op`] can change.
#[derive(Debug, Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Prop {
    /// `[x, y, z]`
    Location,
    /// `[x, y]`
    Pivot,
    /// `[x, y]`
    Scale,
    /// `[x, y]`, radians
    Skew,
    /// `[degrees]`
    Rotation,
    /// `[0..1]`
    Opacity,
    /// `[r, g, b, a]`, each 0..1
    FillColor,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub enum Op {
    /// A live shape such as `rect` or `ellipse`, on top of the layers in `parent` (group ids;
    /// empty for the main scene). It is centered and lasts as long as the longest layer there.
    AddShape { parent: Vec<i64>, shape: String, label: String },
    Remove { path: Vec<i64> },
    /// Moves a layer to `index` among its siblings; 0 is the bottom.
    Move { path: Vec<i64>, index: usize },
    /// Puts a copy with a new id directly above the layer.
    Duplicate { path: Vec<i64> },
    SetLabel { path: Vec<i64>, label: String },
    SetHidden { path: Vec<i64>, hidden: bool },
    /// Milliseconds on the parent timeline; `end_ms` is exclusive.
    SetTiming { path: Vec<i64>, start_ms: i32, end_ms: i32 },
    /// An AM blend mode id such as `normal` or `soft-light`.
    SetBlending { path: Vec<i64>, mode: String },
    /// On a keyframed value, sets the keyframe at `at` (adding one if none is there) and needs
    /// `at`. On a static value, sets the value and ignores `at`.
    SetValue { path: Vec<i64>, prop: Prop, value: Vec<f32>, at: Option<f32> },
    /// Turning keyframes on keeps the static value as one keyframe at `at`. Turning them off
    /// keeps the value at `at` as the static value.
    SetKeyed { path: Vec<i64>, prop: Prop, keyed: bool, at: f32 },
    /// Removing the last keyframe leaves its value as the static value.
    RemoveKeyframe { path: Vec<i64>, prop: Prop, index: usize },
    /// `easing` in AM's text form, such as `cubicBezier 0.42 0.0 0.58 1.0` or `linear`.
    SetEasing { path: Vec<i64>, prop: Prop, index: usize, easing: String },
}

type R<T> = std::result::Result<T, String>;

/// Two keyframes closer than this (a fraction of the layer's duration) are the same keyframe.
const SAME_TIME: f32 = 1e-4;

/// A scene being edited.
pub struct Project {
    pub scene: Scene,
    undo: Vec<Scene>,
    redo: Vec<Scene>,
}

/// shortcut: each undo step keeps a whole copy of the scene; cap it, and move to stored
/// inverse ops if big projects use too much memory.
const HISTORY: usize = 100;

impl Project {
    pub fn new(scene: Scene) -> Self {
        Project { scene, undo: Vec::new(), redo: Vec::new() }
    }

    /// Applies `op` as one undo step. On error the scene is unchanged.
    pub fn apply(&mut self, op: &Op) -> R<()> {
        let mut next = self.scene.clone();
        apply(&mut next, op)?;
        self.undo.push(std::mem::replace(&mut self.scene, next));
        if self.undo.len() > HISTORY {
            self.undo.remove(0);
        }
        self.redo.clear();
        Ok(())
    }

    pub fn undo(&mut self) -> bool {
        let Some(prev) = self.undo.pop() else { return false };
        self.redo.push(std::mem::replace(&mut self.scene, prev));
        true
    }

    pub fn redo(&mut self) -> bool {
        let Some(next) = self.redo.pop() else { return false };
        self.undo.push(std::mem::replace(&mut self.scene, next));
        true
    }

    pub fn can_undo(&self) -> bool {
        !self.undo.is_empty()
    }

    pub fn can_redo(&self) -> bool {
        !self.redo.is_empty()
    }
}

/// The layer list `parent` names (group ids from the main scene down) and that scene's size.
fn layers<'a>(scene: &'a mut Scene, parent: &[i64]) -> R<&'a mut Scene> {
    let Some((id, rest)) = parent.split_first() else { return Ok(scene) };
    match scene.elements.iter_mut().find(|e| e.id == *id).map(|e| &mut e.kind) {
        Some(ElementKind::Nested { scene, .. }) => layers(scene, rest),
        Some(_) => Err(format!("layer {id} is not a group")),
        None => Err(format!("no layer {id}")),
    }
}

/// The sibling list holding the layer `path` names, and its index there.
fn find<'a>(scene: &'a mut Scene, path: &[i64]) -> R<(&'a mut Vec<SceneElement>, usize)> {
    let Some((id, parent)) = path.split_last() else { return Err("empty path".into()) };
    let list = &mut layers(scene, parent)?.elements;
    let i = list.iter().position(|e| e.id == *id).ok_or(format!("no layer {id}"))?;
    Ok((list, i))
}

fn element<'a>(scene: &'a mut Scene, path: &[i64]) -> R<&'a mut SceneElement> {
    let (list, i) = find(scene, path)?;
    Ok(&mut list[i])
}

/// Largest id anywhere in the project, so a new id is unique at every level.
fn max_id(scene: &Scene) -> i64 {
    scene
        .elements
        .iter()
        .map(|e| match &e.kind {
            ElementKind::Nested { scene, .. } => e.id.max(max_id(scene)),
            _ => e.id,
        })
        .max()
        .unwrap_or(0)
}

trait Floats: Lerp {
    fn from_floats(v: &[f32]) -> Option<Self>;
    fn to_floats(&self) -> Vec<f32>;
}

impl Floats for f32 {
    fn from_floats(v: &[f32]) -> Option<Self> {
        match v {
            [x] => Some(*x),
            _ => None,
        }
    }

    fn to_floats(&self) -> Vec<f32> {
        vec![*self]
    }
}

impl Floats for Vec2 {
    fn from_floats(v: &[f32]) -> Option<Self> {
        v.try_into().ok()
    }

    fn to_floats(&self) -> Vec<f32> {
        self.to_vec()
    }
}

impl Floats for Vec3 {
    fn from_floats(v: &[f32]) -> Option<Self> {
        v.try_into().ok()
    }

    fn to_floats(&self) -> Vec<f32> {
        self.to_vec()
    }
}

impl Floats for Color {
    fn from_floats(v: &[f32]) -> Option<Self> {
        match v {
            [r, g, b, a] if v.iter().all(|c| (0.0..=1.0).contains(c)) => Some(Color { r: *r, g: *g, b: *b, a: *a }),
            _ => None,
        }
    }

    fn to_floats(&self) -> Vec<f32> {
        vec![self.r, self.g, self.b, self.a]
    }
}

/// Runs `$body` with `$k` bound to the keyable `$prop` names on layer `$e`.
macro_rules! on_prop {
    ($e:expr, $prop:expr, $k:ident => $body:expr) => {
        match $prop {
            Prop::Location => { let $k = &mut $e.transform.location; $body }
            Prop::Pivot => { let $k = &mut $e.transform.pivot; $body }
            Prop::Scale => { let $k = &mut $e.transform.scale; $body }
            Prop::Skew => { let $k = &mut $e.transform.skew; $body }
            Prop::Rotation => { let $k = &mut $e.transform.rotation; $body }
            Prop::Opacity => { let $k = &mut $e.transform.opacity; $body }
            Prop::FillColor => { let $k = &mut $e.fill_color; $body }
        }
    };
}

fn check_time(at: f32) -> R<f32> {
    if at.is_finite() { Ok(at) } else { Err(format!("bad keyframe time {at}")) }
}

fn set_value<T: Floats>(k: &mut Keyable<T>, prop: Prop, value: &[f32], at: Option<f32>) -> R<()> {
    let value = T::from_floats(value)
        .filter(|_| value.iter().all(|v| v.is_finite()))
        .ok_or(format!("{prop:?} takes a different value than {value:?}"))?;
    if !k.keyed {
        k.keyframes[0].value = value;
        return Ok(());
    }
    let at = check_time(at.ok_or(format!("{prop:?} has keyframes; give the time `at`"))?)?;
    match k.keyframes.iter_mut().find(|f| (f.t - at).abs() < SAME_TIME) {
        Some(f) => f.value = value,
        None => {
            let i = k.keyframes.iter().position(|f| f.t > at).unwrap_or(k.keyframes.len());
            k.keyframes.insert(i, Keyframe { t: at, value, easing: Easing::Linear, smoothing_auto: false });
        }
    }
    Ok(())
}

fn set_keyed<T: Floats>(k: &mut Keyable<T>, keyed: bool, at: f32) -> R<()> {
    let at = check_time(at)?;
    if k.keyed == keyed {
        return Ok(());
    }
    let value = k.value_at(at);
    let animators = std::mem::take(&mut k.animators);
    *k = Keyable { animators, ..Keyable::constant(value) };
    if keyed {
        k.keyed = true;
        k.keyframes[0].t = at;
    }
    Ok(())
}

fn remove_keyframe<T: Floats>(k: &mut Keyable<T>, index: usize) -> R<()> {
    if !k.keyed || index >= k.keyframes.len() {
        return Err(format!("no keyframe {index}"));
    }
    let f = k.keyframes.remove(index);
    if k.keyframes.is_empty() {
        let animators = std::mem::take(&mut k.animators);
        *k = Keyable { animators, ..Keyable::constant(f.value) };
    }
    Ok(())
}

fn set_easing<T>(k: &mut Keyable<T>, index: usize, easing: &str) -> R<()> {
    let e = Easing::parse(easing)?.ok_or(format!("unknown easing `{easing}`"))?;
    match k.keyframes.get_mut(index).filter(|_| k.keyed) {
        Some(f) => {
            f.easing = e;
            Ok(())
        }
        None => Err(format!("no keyframe {index}")),
    }
}

/// Applies `op` to `scene`. On error `scene` may be partly changed; [`Project::apply`] works on a copy.
pub fn apply(scene: &mut Scene, op: &Op) -> R<()> {
    match op {
        Op::AddShape { parent, shape, label } => {
            // Dots only between parts, as in `callout.roundrect`.
            let part = |p: &str| !p.is_empty() && p.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-');
            if !shape.split('.').all(part) {
                return Err(format!("bad shape name `{shape}`"));
            }
            let id = max_id(scene) + 1;
            let target = layers(scene, parent)?;
            let end_time = target.elements.iter().map(|e| e.end_time).max().filter(|t| *t > 0).unwrap_or(5000);
            let mut e = new_layer(id, label, end_time);
            e.transform.location = Keyable::constant([target.width as f32 / 2.0, target.height as f32 / 2.0, 0.0]);
            e.kind = ElementKind::Shape {
                live: Some(format!("com.alightcreative.shapes.{shape}")),
                properties: Vec::new(),
                path: Vec::new(),
            };
            target.elements.push(e);
        }
        Op::Remove { path } => {
            let (list, i) = find(scene, path)?;
            let id = list.remove(i).id;
            // shortcut: children of a removed parent lose the link without keeping their on-screen
            // place; AM's behavior here is not traced.
            for e in list.iter_mut().filter(|e| e.parent == Some(id)) {
                e.parent = None;
            }
        }
        Op::Move { path, index } => {
            let (list, i) = find(scene, path)?;
            if *index >= list.len() {
                return Err(format!("index {index} is past the last layer"));
            }
            let e = list.remove(i);
            list.insert(*index, e);
        }
        Op::Duplicate { path } => {
            let id = max_id(scene) + 1;
            let (list, i) = find(scene, path)?;
            let copy = SceneElement { id, ..list[i].clone() };
            list.insert(i + 1, copy);
        }
        Op::SetLabel { path, label } => element(scene, path)?.label = label.clone(),
        Op::SetHidden { path, hidden } => element(scene, path)?.hidden = *hidden,
        Op::SetTiming { path, start_ms, end_ms } => {
            if end_ms <= start_ms {
                return Err("end must be after start".into());
            }
            let e = element(scene, path)?;
            (e.start_time, e.end_time) = (*start_ms, *end_ms);
        }
        Op::SetBlending { path, mode } => {
            if !scene::BLEND_MODES.contains(&mode.as_str()) {
                return Err(format!("unknown blend mode `{mode}`"));
            }
            element(scene, path)?.blending = mode.clone();
        }
        Op::SetValue { path, prop, value, at } => {
            let e = element(scene, path)?;
            on_prop!(e, prop, k => set_value(k, *prop, value, *at))?;
        }
        Op::SetKeyed { path, prop, keyed, at } => {
            let e = element(scene, path)?;
            on_prop!(e, prop, k => set_keyed(k, *keyed, *at))?;
        }
        Op::RemoveKeyframe { path, prop, index } => {
            let e = element(scene, path)?;
            on_prop!(e, prop, k => remove_keyframe(k, *index))?;
        }
        Op::SetEasing { path, prop, index, easing } => {
            let e = element(scene, path)?;
            on_prop!(e, prop, k => set_easing(k, *index, easing))?;
        }
    }
    Ok(())
}

/// The layer tree for the app's editor, top layer first in each list, with the editable values
/// as they are at `t_ms` on the main timeline. Each layer has `path`, `id`, `label`, `kind`,
/// `hidden`, `start_ms`, `end_ms`, `blending`, `children` (groups only) and `props`: for each
/// [`Prop`] it has, `value`, `keyed` and `keys` (`t` and `easing` of every keyframe).
pub fn outline(scene: &Scene, t_ms: f64) -> Value {
    fn prop<T: Floats>(k: &Keyable<T>, t: f32) -> Value {
        let keys: Vec<Value> =
            k.keyframes.iter().map(|f| json!({ "t": f.t, "easing": write::easing(&f.easing) })).collect();
        json!({ "value": k.value_at(t).to_floats(), "keyed": k.keyed, "keys": if k.keyed { keys } else { Vec::new() } })
    }
    fn layers(scene: &Scene, parent: &[i64], t_ms: f64) -> Vec<Value> {
        scene
            .elements
            .iter()
            .rev()
            .map(|e| {
                let path: Vec<i64> = parent.iter().copied().chain([e.id]).collect();
                let span = (e.end_time - e.start_time).max(1) as f64;
                let t = ((t_ms - e.start_time as f64) / span) as f32;
                let (kind, visual) = match &e.kind {
                    ElementKind::Shape { .. } => ("shape", true),
                    ElementKind::Drawing(_) => ("drawing", true),
                    ElementKind::Text(_) => ("text", true),
                    ElementKind::Nested { .. } => ("group", true),
                    ElementKind::Audio => ("audio", false),
                    ElementKind::Camera(_) => ("camera", false),
                    ElementKind::NullObject => ("null", false),
                };
                let mut props = serde_json::Map::new();
                if kind != "audio" {
                    let tr = &e.transform;
                    props.insert("location".into(), prop(&tr.location, t));
                    props.insert("pivot".into(), prop(&tr.pivot, t));
                    props.insert("scale".into(), prop(&tr.scale, t));
                    props.insert("skew".into(), prop(&tr.skew, t));
                    props.insert("rotation".into(), prop(&tr.rotation, t));
                    props.insert("opacity".into(), prop(&tr.opacity, t));
                }
                if visual {
                    props.insert("fill_color".into(), prop(&e.fill_color, t));
                }
                let mut v = json!({
                    "path": path,
                    "id": e.id,
                    "label": e.label,
                    "kind": kind,
                    "hidden": e.hidden,
                    "start_ms": e.start_time,
                    "end_ms": e.end_time,
                    "blending": e.blending,
                    "props": props,
                });
                if let ElementKind::Shape { live, .. } = &e.kind {
                    v["live"] = live.is_some().into();
                }
                if let ElementKind::Nested { scene, .. } = &e.kind {
                    // shortcut: group children are timed as if the group starts its scene at its start
                    // time; retiming (stretch, loop) is ignored for these displayed values.
                    v["children"] = layers(scene, &path, t_ms - e.start_time as f64).into();
                }
                v
            })
            .collect()
    }
    json!(layers(scene, &[], t_ms))
}

/// A layer with AM's defaults for every common part.
fn new_layer(id: i64, label: &str, end_time: i32) -> SceneElement {
    SceneElement {
        id,
        tag: None,
        label: label.to_owned(),
        hidden: false,
        start_time: 0,
        end_time,
        clipping_mask: false,
        fill_type: FillType::Color,
        blending: "normal".into(),
        fill_image: None,
        fill_video: None,
        src: None,
        in_time: 0,
        out_time: i32::MAX,
        looped: false,
        media_fill_mode: MediaFillMode::Fill,
        parent: None,
        template_pp_id: None,
        preset_id: None,
        transform: Transform::default(),
        fill_color: Keyable::constant(Color::WHITE),
        gradient: Gradient::default(),
        effects: Vec::new(),
        gain: Keyable::constant(1.0),
        speed_map: Keyable::constant(1.0),
        borders: Vec::new(),
        stroke: None,
        shadow: None,
        kind: ElementKind::NullObject,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn op(json: &str) -> Op {
        serde_json::from_str(json).unwrap()
    }

    fn project() -> Project {
        let mut scene = Scene { width: 1000, height: 500, ..Scene::default() };
        let mut group = new_layer(7, "group", 2000);
        let mut inner = Scene::default();
        inner.elements.push(new_layer(3, "inner", 1000));
        group.kind = ElementKind::Nested { link: None, properties: Vec::new(), scene: Box::new(inner) };
        scene.elements.push(group);
        Project::new(scene)
    }

    #[test]
    fn layers_are_added_moved_copied_and_removed_with_undo() {
        let mut p = project();
        p.apply(&op(r#"{"op":"add_shape","parent":[],"shape":"rect","label":"box"}"#)).unwrap();
        let e = &p.scene.elements[1];
        assert_eq!((e.id, e.end_time, e.transform.location.keyframes[0].value), (8, 2000, [500.0, 250.0, 0.0]));
        p.apply(&op(r#"{"op":"add_shape","parent":[],"shape":"callout.roundrect","label":""}"#)).unwrap();
        assert_eq!(outline(&p.scene, 0.0)[0]["live"], json!(true));
        p.undo();
        p.apply(&op(r#"{"op":"duplicate","path":[8]}"#)).unwrap();
        p.apply(&op(r#"{"op":"move","path":[9],"index":0}"#)).unwrap();
        let ids: Vec<i64> = p.scene.elements.iter().map(|e| e.id).collect();
        assert_eq!(ids, [9, 7, 8]);
        p.apply(&op(r#"{"op":"set_label","path":[7,3],"label":"renamed"}"#)).unwrap();
        let ElementKind::Nested { scene, .. } = &p.scene.elements[1].kind else { panic!() };
        assert_eq!(scene.elements[0].label, "renamed");
        p.apply(&op(r#"{"op":"remove","path":[7]}"#)).unwrap();
        assert_eq!(p.scene.elements.len(), 2);

        for _ in 0..5 {
            assert!(p.undo());
        }
        assert!(!p.undo());
        assert_eq!(p.scene, project().scene);
        assert!(p.redo() && p.can_redo());
        assert_eq!(p.scene.elements.len(), 2);
        p.apply(&op(r#"{"op":"set_hidden","path":[8],"hidden":true}"#)).unwrap();
        assert!(!p.can_redo());
    }

    #[test]
    fn keyframes_are_set_toggled_removed_and_eased() {
        let mut p = project();
        let path = r#""path":[7],"prop":"opacity""#;
        p.apply(&op(&format!(r#"{{"op":"set_value",{path},"value":[0.5],"at":0.3}}"#))).unwrap();
        p.apply(&op(&format!(r#"{{"op":"set_keyed",{path},"keyed":true,"at":0.0}}"#))).unwrap();
        p.apply(&op(&format!(r#"{{"op":"set_value",{path},"value":[1.0],"at":1.0}}"#))).unwrap();
        p.apply(&op(&format!(r#"{{"op":"set_value",{path},"value":[0.0],"at":0.5}}"#))).unwrap();
        p.apply(&op(&format!(r#"{{"op":"set_value",{path},"value":[0.2],"at":0.50001}}"#))).unwrap();
        p.apply(&op(&format!(r#"{{"op":"set_easing",{path},"index":1,"easing":"cubicBezier 0.42 0.0 0.58 1.0"}}"#)))
            .unwrap();
        let k = &p.scene.elements[0].transform.opacity;
        let keys: Vec<(f32, f32)> = k.keyframes.iter().map(|f| (f.t, f.value)).collect();
        assert_eq!(keys, [(0.0, 0.5), (0.5, 0.2), (1.0, 1.0)]);
        assert!(matches!(k.keyframes[1].easing, Easing::CubicBezier { .. }));

        p.apply(&op(&format!(r#"{{"op":"set_keyed",{path},"keyed":false,"at":0.5}}"#))).unwrap();
        let k = &p.scene.elements[0].transform.opacity;
        assert_eq!((k.keyed, k.keyframes.len(), k.keyframes[0].value), (false, 1, 0.2));

        p.undo();
        for i in [2, 1, 0] {
            p.apply(&op(&format!(r#"{{"op":"remove_keyframe",{path},"index":{i}}}"#))).unwrap();
        }
        let k = &p.scene.elements[0].transform.opacity;
        assert_eq!((k.keyed, k.keyframes[0].value), (false, 0.5));
    }

    #[test]
    fn outline_lists_layers_top_first_with_values_at_a_time() {
        let mut p = project();
        p.apply(&op(r#"{"op":"add_shape","parent":[],"shape":"rect","label":"box"}"#)).unwrap();
        p.apply(&op(r#"{"op":"set_keyed","path":[8],"prop":"rotation","keyed":true,"at":0}"#)).unwrap();
        p.apply(&op(r#"{"op":"set_value","path":[8],"prop":"rotation","value":[90],"at":1}"#)).unwrap();
        p.apply(&op(r#"{"op":"set_easing","path":[8],"prop":"rotation","index":1,"easing":"step 1.0 0.0"}"#)).unwrap();
        let o = outline(&p.scene, 1000.0);
        assert_eq!(o[0]["label"], "box");
        assert_eq!(o[0]["props"]["fill_color"]["value"], json!([1.0, 1.0, 1.0, 1.0]));
        let rot = &o[0]["props"]["rotation"];
        assert_eq!((rot["keyed"].clone(), rot["keys"][1]["easing"].clone()), (json!(true), json!("step 1.0 0.0")));
        assert_eq!(o[1]["kind"], "group");
        assert_eq!(o[1]["children"][0]["path"], json!([7, 3]));
        assert_eq!(o[1]["props"]["opacity"], json!({ "value": [1.0], "keyed": false, "keys": [] }));
        let at_end = outline(&p.scene, 2000.0);
        assert_eq!(at_end[0]["props"]["rotation"]["value"], json!([90.0]));
    }

    #[test]
    fn bad_ops_fail_and_change_nothing() {
        let mut p = project();
        for bad in [
            r#"{"op":"set_value","path":[7],"prop":"location","value":[1,2]}"#,
            r#"{"op":"set_value","path":[7],"prop":"fill_color","value":[1,0,0,2]}"#,
            r#"{"op":"set_value","path":[99],"prop":"opacity","value":[1]}"#,
            r#"{"op":"set_label","path":[3],"label":"x"}"#,
            r#"{"op":"set_label","path":[7,3,1],"label":"x"}"#,
            r#"{"op":"set_timing","path":[7],"start_ms":500,"end_ms":500}"#,
            r#"{"op":"set_blending","path":[7],"mode":"glow"}"#,
            r#"{"op":"remove_keyframe","path":[7],"prop":"scale","index":0}"#,
            r#"{"op":"set_easing","path":[7],"prop":"scale","index":0,"easing":"linear"}"#,
            r#"{"op":"move","path":[7],"index":1}"#,
            r#"{"op":"add_shape","parent":[],"shape":"../x","label":""}"#,
            r#"{"op":"add_shape","parent":[],"shape":"callout..x","label":""}"#,
        ] {
            assert!(p.apply(&op(bad)).is_err(), "{bad}");
        }
        p.apply(&op(r#"{"op":"set_keyed","path":[7],"prop":"scale","keyed":true,"at":0}"#)).unwrap();
        assert!(p.apply(&op(r#"{"op":"set_value","path":[7],"prop":"scale","value":[2,2]}"#)).is_err());
        assert!(p.apply(&op(r#"{"op":"set_easing","path":[7],"prop":"scale","index":0,"easing":"wobble"}"#)).is_err());
        assert!(serde_json::from_str::<Op>(r#"{"op":"set_hidden","path":[7],"hidden":true,"x":1}"#).is_err());
        p.undo();
        assert_eq!(p.scene, project().scene);
    }
}
