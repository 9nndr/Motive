//! Live shapes: AM's bundled `shapes/*.xml`, whose `getPath(params)` scripts run in QuickJS
//! (spec 03 §3).

use am_core::Document;
use am_core::model::eval::Env;
use am_core::model::{Contour, ElementKind, Keyable, PropValue, Property, Scene, Vec2};
use rquickjs::{CatchResultExt, Context, Function, Object, Runtime, Value};
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::Path;

/// One knot in absolute layer coordinates.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Knot {
    pub p: Vec2,
    pub handle_in: Option<Vec2>,
    pub handle_out: Option<Vec2>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Outline {
    pub knots: Vec<Knot>,
    pub closed: bool,
    /// A hole (path shapes only).
    pub exclude: bool,
}

#[derive(Debug, Clone, PartialEq)]
enum Param {
    Num(f64),
    Bool(bool),
    Vec2(Vec2),
}

struct ShapeDef {
    params: Vec<(String, Param)>,
    handles: Vec<HandleDef>,
    script: String,
    deprecated: bool,
}

/// A live shape's `<handle>` (LiveShapeParserKt): what dragging it on the preview edits.
#[derive(Debug, Clone, PartialEq)]
pub struct HandleDef {
    pub id: String,
    pub param: String,
    /// x, y, xy, axis, angle or radius.
    pub kind: String,
    pub invert_x: bool,
    pub invert_y: bool,
    pub lock_ratio: bool,
    /// round or square.
    pub style: String,
    /// none, dot, hollow-dot, grip, arrow or hollow-arrow.
    pub icon: String,
}

/// `PositionedShapeHandle`: a handle where `getHandles` puts it, in layer coordinates, and the
/// unit axis its icon and square follow.
#[derive(Debug, Clone, PartialEq)]
pub struct PlacedHandle {
    pub def: HandleDef,
    pub pos: Vec2,
    pub axis: Vec2,
}

/// `LiveShapeKt.liveShapeSortOrder`: the add menu lists these first, in this order.
const MENU_ORDER: [&str; 16] = [
    "circle", "pie", "rect", "roundrect", "poly", "star", "plus", "multifoil", "line", "arc", "arrow",
    "wideline", "triangle", "quad", "penta", "callout.roundrect",
];

/// Definitions loaded from an extracted AM `assets` folder.
pub struct Assets {
    shapes: HashMap<String, ShapeDef>,
    pub effects: HashMap<String, crate::effects::EffectDef>,
    pub(crate) runtime: Runtime,
    contexts: RefCell<HashMap<String, Context>>,
    /// Effect script contexts by effect id.
    pub(crate) fx_contexts: RefCell<HashMap<String, Context>>,
    /// Font files from the `fonts` folder next to `shapes/`, by file name; the APK ships none.
    pub fonts: HashMap<String, Vec<u8>>,
}

impl Assets {
    /// `dir` is the APK's `assets` folder; `shapes/` and `effects/` are read.
    pub fn load(dir: &Path) -> Result<Assets, String> {
        let mut shapes = HashMap::new();
        let shape_dir = dir.join("shapes");
        let entries = std::fs::read_dir(&shape_dir).map_err(|e| format!("{}: {e}", shape_dir.display()))?;
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().is_none_or(|x| x != "xml") {
                continue;
            }
            let bytes = std::fs::read(&path).map_err(|e| format!("{}: {e}", path.display()))?;
            let doc = Document::parse(&bytes).map_err(|e| format!("{}: {e}", path.display()))?;
            let root = doc.root().ok_or_else(|| format!("{}: empty", path.display()))?;
            let Some(id) = root.attr("id") else { continue };
            let deprecated = root.attr("deprecated").as_deref() == Some("true");
            let mut params = Vec::new();
            let mut handles = Vec::new();
            let mut script = String::new();
            for c in root.elements() {
                match c.name().as_str() {
                    "params" => {
                        for p in c.elements() {
                            let (Some(pid), Some(d)) = (p.attr("id"), p.attr("default")) else { continue };
                            let value = match p.name().as_str() {
                                "point" => {
                                    let v: Vec<f32> = d.split(',').filter_map(|x| x.trim().parse().ok()).collect();
                                    if v.len() != 2 {
                                        return Err(format!("{}: bad point default `{d}`", path.display()));
                                    }
                                    Param::Vec2([v[0], v[1]])
                                }
                                "switch" => Param::Bool(d == "true"),
                                _ => Param::Num(d.trim().parse().map_err(|_| {
                                    format!("{}: bad default `{d}` for `{pid}`", path.display())
                                })?),
                            };
                            params.push((pid, value));
                        }
                    }
                    "script" => script.push_str(&c.text()),
                    "handle" => {
                        let (Some(hid), Some(param)) = (c.attr("id"), c.attr("param")) else { continue };
                        let invert = c.attr("invert").unwrap_or_default();
                        handles.push(HandleDef {
                            id: hid,
                            param,
                            kind: c.attr("type").unwrap_or_default(),
                            invert_x: invert.contains('x'),
                            invert_y: invert.contains('y'),
                            lock_ratio: c.attr("lock-ratio").as_deref() == Some("true"),
                            style: c.attr("style").unwrap_or_else(|| "round".into()),
                            icon: c.attr("icon").unwrap_or_else(|| "none".into()),
                        });
                    }
                    _ => {}
                }
            }
            shapes.insert(id, ShapeDef { params, handles, script, deprecated });
        }
        let runtime = Runtime::new().map_err(|e| e.to_string())?;
        let effects = crate::effects::load(&dir.join("effects"))?;
        let fonts = std::fs::read_dir(dir.join("fonts"))
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|f| Some((f.file_name().into_string().ok()?, std::fs::read(f.path()).ok()?)))
            .collect();
        Ok(Assets { shapes, effects, runtime, contexts: Default::default(), fx_contexts: Default::default(), fonts })
    }

    /// The live shapes AM's add menu offers (`EditActivity.shapeList`): not deprecated, in
    /// `MENU_ORDER` and then the rest (AM leaves their order to a hash map; here it is by id),
    /// each with its short id (`rect` for `com.alightcreative.shapes.rect`) and its outline with
    /// default parameters.
    pub fn menu_shapes(&self) -> Result<Vec<(String, Outline)>, String> {
        let mut ids: Vec<&str> = self
            .shapes
            .iter()
            .filter(|(_, d)| !d.deprecated)
            .filter_map(|(id, _)| id.strip_prefix("com.alightcreative.shapes."))
            .collect();
        ids.sort_by_key(|id| (MENU_ORDER.iter().position(|o| o == id).unwrap_or(1000), *id));
        let env = Env { time: 0.0, previous_time: 0.0, duration_s: 1.0 };
        ids.into_iter()
            .map(|id| Ok((id.to_owned(), self.live_outline(&format!("com.alightcreative.shapes.{id}"), &[], &env)?)))
            .collect()
    }

    /// Gives every live shape in `scene` (groups included) the parameters it lacks, at their
    /// definition default, as AM does when it reads a shape (`ShapeElementTypeImpl` unserialize)
    /// or adds one. Shapes of an unknown id are left alone.
    pub fn fill_live_params(&self, scene: &mut Scene) {
        use crate::effects::ParamKind as K;
        for e in &mut scene.elements {
            // AM reads a missing effect param as its default (UserParameter); so does the panel.
            for fx in &mut e.effects {
                let Some(def) = self.effects.get(fx.id.as_str()) else { continue };
                for p in &def.params {
                    if fx.properties.iter().any(|q| q.name == p.id) {
                        continue;
                    }
                    let value = match p.kind {
                        K::Float(v, _) => PropValue::Float(Keyable::constant(v)),
                        K::Int(v) => PropValue::Int(v),
                        K::Bool(v) => PropValue::Bool(v),
                        K::Color(c) => PropValue::Color(Keyable::constant(c)),
                        K::Vec2(v) => PropValue::Vec2(Keyable::constant(v)),
                        K::Vec3(v) => PropValue::Vec3(Keyable::constant(v)),
                        K::Quat(v) => PropValue::Quat(Keyable::constant(v)),
                        _ => continue,
                    };
                    fx.properties.push(Property { name: p.id.clone(), value });
                }
            }
            match &mut e.kind {
                ElementKind::Shape { live: Some(id), properties, .. } => {
                    let Some(def) = self.shapes.get(id.as_str()) else { continue };
                    for (name, default) in &def.params {
                        if properties.iter().any(|p| &p.name == name) {
                            continue;
                        }
                        let value = match default {
                            Param::Num(n) => PropValue::Float(Keyable::constant(*n as f32)),
                            Param::Bool(b) => PropValue::Bool(*b),
                            Param::Vec2(v) => PropValue::Vec2(Keyable::constant(*v)),
                        };
                        properties.push(Property { name: name.clone(), value });
                    }
                }
                ElementKind::Nested { scene, .. } => self.fill_live_params(scene),
                _ => {}
            }
        }
    }

    pub fn has_shape(&self, id: &str) -> bool {
        self.shapes.contains_key(id)
    }

    /// Outline of live shape `id` with the element's parameter values at `env`; parameters the
    /// file lacks take the definition default.
    pub fn live_outline(&self, id: &str, props: &[Property], env: &Env) -> Result<Outline, String> {
        self.call(id, props, env, "getPath", |_, result| Ok(script_outline(result)))
    }

    /// `LiveShapeScriptKt.getShapeHandles`: every `<handle>` of shape `id`, in file order, where
    /// the script's `getHandles` puts it ((0, 0) when it gives none), with its axis by type.
    pub fn live_handles(&self, id: &str, props: &[Property], env: &Env) -> Result<Vec<PlacedHandle>, String> {
        let defs = &self.shapes.get(id).ok_or_else(|| format!("unknown live shape `{id}`"))?.handles;
        if defs.is_empty() {
            return Ok(Vec::new());
        }
        let found: Vec<Option<(Vec2, Vec2)>> = self.call(id, props, env, "getHandles", |_, result| {
            let Some(obj) = result.as_object() else { return Ok(vec![None; defs.len()]) };
            let f = |v: &Value| v.as_number().map(|n| n as f32);
            let two = |v: &Value| {
                let a = v.as_array()?;
                (a.len() == 2).then(|| Some([f(&a.get(0).ok()?)?, f(&a.get(1).ok()?)?])).flatten()
            };
            Ok(defs
                .iter()
                .map(|d| {
                    let v: Value = obj.get(d.id.as_str()).ok()?;
                    if v.is_array() {
                        return two(&v).map(|p| (p, [0.0, 0.0]));
                    }
                    let o = v.as_object()?;
                    let (x, y): (Value, Value) = (o.get("x").ok()?, o.get("y").ok()?);
                    let axis = o.get::<_, Value>("axis").ok().and_then(|a| two(&a)).unwrap_or([0.0, 0.0]);
                    Some(([f(&x)?, f(&y)?], axis))
                })
                .collect())
        })?;
        let unit = |v: Vec2| {
            let l = v[0].hypot(v[1]);
            if l == 0.0 { v } else { [v[0] / l, v[1] / l] }
        };
        Ok(defs
            .iter()
            .zip(found)
            .map(|(d, f)| {
                let (pos, given) = f.unwrap_or(([0.0, 0.0], [0.0, 0.0]));
                let axis = match d.kind.as_str() {
                    "x" => [1.0, 0.0],
                    "y" => [0.0, 1.0],
                    "xy" => [1.0, 1.0],
                    // perpCCw(normalize(pos)).
                    "angle" => {
                        let n = unit(pos);
                        [n[1], -n[0]]
                    }
                    "radius" => unit(pos),
                    _ => unit(given),
                };
                PlacedHandle { def: d.clone(), pos, axis }
            })
            .collect())
    }

    /// Calls `function(params)` in shape `id`'s script with the element's values at `env`.
    fn call<T>(
        &self,
        id: &str,
        props: &[Property],
        env: &Env,
        function: &str,
        read: impl for<'js> FnOnce(rquickjs::Ctx<'js>, Value<'js>) -> rquickjs::Result<T>,
    ) -> Result<T, String> {
        let def = self.shapes.get(id).ok_or_else(|| format!("unknown live shape `{id}`"))?;
        let mut contexts = self.contexts.borrow_mut();
        if !contexts.contains_key(id) {
            let ctx = Context::full(&self.runtime).map_err(|e| e.to_string())?;
            ctx.with(|ctx| {
                ctx.eval::<(), _>("var AM = { log: function () {} };").catch(&ctx).map_err(|e| e.to_string())?;
                ctx.eval::<(), _>(def.script.as_str()).catch(&ctx).map_err(|e| e.to_string())
            })
            .map_err(|e| format!("{id}: script failed: {e}"))?;
            contexts.insert(id.to_owned(), ctx);
        }
        contexts[id]
            .with(|ctx| {
                let params = Object::new(ctx.clone())?;
                for (name, default) in &def.params {
                    let given = props.iter().find(|p| &p.name == name).map(|p| &p.value);
                    let value = match (given, default) {
                        (Some(PropValue::Float(k)), _) => Param::Num(k.at(env) as f64),
                        (Some(PropValue::Int(i)), _) => Param::Num(*i as f64),
                        (Some(PropValue::Bool(b)), _) => Param::Bool(*b),
                        (Some(PropValue::Vec2(k)), _) => Param::Vec2(k.at(env)),
                        (_, d) => d.clone(),
                    };
                    match value {
                        Param::Num(n) => params.set(name.as_str(), n)?,
                        Param::Bool(b) => params.set(name.as_str(), b)?,
                        Param::Vec2([x, y]) => {
                            let o = Object::new(ctx.clone())?;
                            o.set("x", x)?;
                            o.set("y", y)?;
                            params.set(name.as_str(), o)?;
                        }
                    }
                }
                let f: Function = ctx.globals().get(function)?;
                let result: Value = f.call((params,))?;
                read(ctx, result)
            })
            .map_err(|e: rquickjs::Error| format!("{id}: {function} failed: {e}"))
    }
}

fn pair(v: &Value) -> Option<Vec2> {
    let a = v.as_array()?;
    Some([a.get::<f64>(0).ok()? as f32, a.get::<f64>(1).ok()? as f32])
}

/// `cubicBSplineFromScriptResult`: `[x,y]` corners, `{p,in,out}` knots, `{closed}`.
fn script_outline(result: Value) -> Outline {
    let mut out = Outline { knots: Vec::new(), closed: true, exclude: false };
    let Some(items) = result.as_array().cloned() else { return out };
    for item in items.iter::<Value>().flatten() {
        if let Some(p) = pair(&item) {
            out.knots.push(Knot { p, handle_in: None, handle_out: None });
        } else if let Some(o) = item.as_object() {
            let get = |k: &str| o.get::<_, Value>(k).ok().and_then(|v| pair(&v));
            if let Some(p) = get("p") {
                out.knots.push(Knot { p, handle_in: get("in"), handle_out: get("out") });
            } else if let Ok(c) = o.get::<_, bool>("closed") {
                out.closed = c;
            }
        }
    }
    out
}

/// Outline of a path shape's contours at `env`; handles become absolute.
pub fn path_outline(contours: &[Contour], env: &Env) -> Vec<Outline> {
    contours
        .iter()
        .map(|c| Outline {
            knots: c
                .knots
                .iter()
                .map(|k| {
                    let p = k.p.at(env);
                    let abs = |h: &Option<am_core::model::Keyable<Vec2>>| {
                        h.as_ref().map(|h| {
                            let o = h.at(env);
                            [p[0] + o[0], p[1] + o[1]]
                        })
                    };
                    Knot { p, handle_in: abs(&k.handle_in), handle_out: abs(&k.handle_out) }
                })
                .collect(),
            closed: c.closed,
            exclude: c.exclude,
        })
        .collect()
}
