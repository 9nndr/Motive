//! `SceneElementRenderingKt.renderWithRepeat`: the copies the repeat effects make of a layer, after
//! its scripts and before its parent and camera.

use crate::effects::{self, UValue};
use crate::shapes::Assets;
use am_core::model::eval::{Env, TransformValue};
use am_core::model::{Color, Easing, SceneElement};

/// AM takes every effect whose id starts with this as a repeat (`needsSpecialCaseRender`).
pub const REPEAT: &str = "com.alightcreative.effects.repeat";

/// One copy: its transform before parenting, its fill color, and the factor the repeat effects
/// multiplied its opacity by.
#[derive(Debug, Clone, Copy)]
pub struct Copy {
    pub tv: TransformValue,
    pub fill: Color,
    pub alpha: f32,
}

/// The copies of `e` in drawing order. Each repeat effect, in order, replaces every copy so far by
/// its own copies of it. An effect Motive cannot repeat yet is reported and left out.
pub fn copies(e: &SceneElement, assets: &Assets, env: &Env, tv: TransformValue, fill: Color, report: &mut dyn FnMut(String)) -> Vec<Copy> {
    let mut out = vec![Copy { tv, fill, alpha: 1.0 }];
    for fx in e.effects.iter().filter(|f| f.id.starts_with(REPEAT) && !f.hidden) {
        let Some(def) = assets.effects.get(&fx.id) else {
            report(format!("effect {} not in assets", fx.id));
            continue;
        };
        let p = Params(effects::param_values(def, &fx.properties, env));
        let mut next = Vec::new();
        for c in &out {
            match expand(&fx.id, &p, c) {
                Ok(cs) => next.extend(cs),
                Err(why) => {
                    report(why);
                    next = out.clone();
                    break;
                }
            }
        }
        out = next;
    }
    out
}

struct Params(Vec<(String, UValue)>);

impl Params {
    fn get(&self, name: &str) -> Option<&UValue> {
        self.0.iter().find(|(n, _)| n == name).map(|(_, v)| v)
    }
    fn f(&self, name: &str, default: f32) -> f32 {
        match self.get(name) {
            Some(UValue::F(v)) => v[0],
            Some(UValue::Int(i)) => *i as f32,
            None => default,
        }
    }
    fn v2(&self, name: &str) -> [f32; 2] {
        match self.get(name) {
            Some(UValue::F(v)) if v.len() >= 2 => [v[0], v[1]],
            _ => [0.0; 2],
        }
    }
    fn on(&self, name: &str) -> bool {
        matches!(self.get(name), Some(UValue::Int(i)) if *i != 0)
    }
    fn int(&self, name: &str) -> i32 {
        match self.get(name) {
            Some(UValue::Int(i)) => *i,
            _ => 0,
        }
    }
    fn color(&self, name: &str) -> Color {
        match self.get(name) {
            Some(UValue::F(v)) if v.len() >= 4 => Color { r: v[0], g: v[1], b: v[2], a: v[3] },
            _ => Color { r: 1.0, g: 1.0, b: 1.0, a: 1.0 },
        }
    }
}

/// Kotlin `Float.roundToInt`.
fn round(x: f32) -> i32 {
    (x + 0.5).floor() as i32
}

fn mix(a: f32, b: f32, t: f32) -> f32 {
    a * (1.0 - t) + b * t
}

fn mix_color(a: Color, b: Color, t: f32) -> Color {
    Color { r: mix(a.r, b.r, t), g: mix(a.g, b.g, t), b: mix(a.b, b.b, t), a: mix(a.a, b.a, t) }
}

/// `RepeatEasingKt.computeRepeatBlend`: the colors of the first and last copy.
fn blend(amount: f32, base: Color, with: Color) -> (Color, Color) {
    if amount <= 0.0 {
        (base, base)
    } else if amount <= 1.0 {
        (base, mix_color(base, with, amount))
    } else {
        (mix_color(base, with, amount - 1.0), with)
    }
}

/// `c` moved by `d`, scaled by `s` about its origin, turned by `deg` and faded by `a`, as
/// `translatedBy`, `scaledBy`, `rotatedBy` and `multOpacityBy` change every keyframe.
fn moved(c: &Copy, d: [f32; 2], s: f32, deg: f32, a: f32, fill: Color) -> Copy {
    let mut tv = c.tv;
    tv.location[0] += d[0];
    tv.location[1] += d[1];
    tv.scale = [tv.scale[0] * s, tv.scale[1] * s];
    tv.rotation += deg;
    tv.opacity *= a;
    Copy { tv, fill, alpha: c.alpha * a }
}

fn expand(id: &str, p: &Params, c: &Copy) -> Result<Vec<Copy>, String> {
    let count = round(p.f("count", 1.0));
    let mut out = Vec::new();
    if id == REPEAT {
        if p.f("time", 0.0) != 0.0 {
            return Err("repeat with a time offset".into());
        }
        let (step, angle, scale, alpha) = (p.v2("offset"), p.f("angle", 0.0), p.f("scale", 1.0), p.f("alpha", 1.0));
        let (mut at, mut s, mut rot, mut a) = ([0.0f32; 2], 1.0, 0.0, 1.0);
        for _ in 0..count {
            if a > 0.0 {
                out.push(moved(c, at, s, rot, a, c.fill));
            }
            at = [at[0] + step[0], at[1] + step[1]];
            s *= scale;
            rot += angle;
            a -= 1.0 - alpha;
        }
        return Ok(out);
    }
    let (start, end) = blend(p.f("blend", 0.0), c.fill, p.color("fillColor"));
    let alt = p.on("colorAltCopies");
    let offset = p.v2("offset");
    let (angle, scale, alpha) = (p.f("angle", 0.0), p.f("scale", 1.0), p.f("alpha", 1.0));
    let fill = |i: i32, v: f32| if alt && i % 2 == 1 { c.fill } else { mix_color(start, end, v) };
    match id {
        "com.alightcreative.effects.repeat.line" => {
            let pos = p.v2("position");
            with_easing(count, p, |i, frac, v| {
                let d = [pos[0] * frac + offset[0] * v, pos[1] * frac + offset[1] * v];
                out.push(moved(c, d, mix(1.0, scale, v), angle * v, mix(1.0, alpha, v), fill(i, v)));
            });
        }
        "com.alightcreative.effects.repeat.grid" => {
            let (pos, stagger) = (p.v2("position"), p.f("stagger", 0.0));
            let n = count;
            with_easing(n * n, p, |i, _, v| {
                let row = i / n.max(1);
                let col = (i - row * n) as f32 / n as f32;
                let d = [pos[0] * col + (row % 2) as f32 * stagger + offset[0] * v, pos[1] * (row as f32 / n as f32) + offset[1] * v];
                out.push(moved(c, d, mix(1.0, scale, v), angle * v, mix(1.0, alpha, v), fill(i, v)));
            });
        }
        "com.alightcreative.effects.repeat.radial" => {
            let (radius, base_scale) = (p.f("radius", 0.0), p.f("baseScale", 1.0));
            let (start_angle, sweep, orientation) = (p.f("startAngle", 0.0), p.f("sweep", 0.0), p.f("orientation", 0.0));
            with_easing(count, p, |i, frac, v| {
                // The pivot moves up by the radius and the layer down by it, so rotating turns the
                // copy around a circle about the layer's place.
                let mut around = *c;
                around.tv.pivot[1] -= radius;
                around.tv.orientation += orientation + angle * v;
                around.tv.size *= base_scale;
                let d = [offset[0] * v, offset[1] * v + radius];
                let turn = (start_angle - sweep / 2.0) + (sweep - sweep / count as f32) * frac;
                out.push(moved(&around, d, mix(1.0, scale, v), turn, mix(1.0, alpha, v), fill(i, v)));
            });
        }
        other => return Err(format!("{other} not drawn yet")),
    }
    Ok(out)
}

/// `RepeatEasingKt.repeatWithEasing`: for each of `n` copies, its index, its place from 0 to 1 in
/// order, and how far the range and easing take it, from 0 to 1.
fn with_easing(n: i32, p: &Params, mut each: impl FnMut(i32, f32, f32)) {
    let (start, end, phase) = (p.f("start", 0.0), p.f("end", 1.0), p.f("phase", 0.0));
    let (ease_in, ease_out) = (p.f("easeIn", 0.0), p.f("easeOut", 0.0));
    let overlap = p.f("overlap", 0.0) + 1.0;
    let span = 2.0 * overlap + n as f32 - 1.0;
    let order: Vec<i32> = match p.on("randomOrder") {
        true => shuffled(n, (15_234_322.0f32 + 35_432_882_176.0f32 * p.f("seed", 0.0)) as i64),
        false => (0..n).collect(),
    };
    for i in 0..n {
        let pos = (order[i as usize] as f32 + overlap) / span + phase;
        let width = overlap / span;
        let mid = pos + width / 2.0;
        let inside = mid >= start && mid <= end;
        let mut v = match p.int("shape") {
            // Square
            1 => {
                let a = ((pos - start) / width).clamp(0.0, 1.0);
                let b = ((end - pos) / width).clamp(0.0, 1.0);
                if start < end { a.min(b) } else { 1.0 - a.max(b) }
            }
            // Smooth: a bell over the range. AM writes e as 2.71828.
            #[allow(clippy::approx_constant)]
            2 if inside => {
                let d = ((mid - start) / (end - start)) as f64 - 0.5;
                2.71828f64.powf(-(d * 2.0 * std::f64::consts::PI).powi(2) / 2.0) as f32
            }
            // Triangle
            3 if inside => {
                let t = (mid - start) / (end - start);
                if t < 0.5 { t * 2.0 } else { (1.0 - t) * 2.0 }
            }
            // Ramp
            0 => (mid - start) / (end - start).clamp(0.0, 1.0),
            _ => 0.0,
        };
        let frac = if n <= 1 { 0.0 } else { i as f32 / (n as f32 - 1.0) };
        if ease_in != 0.0 || ease_out != 0.0 {
            let p1 = [(ease_in / 2.0).max(0.0), (-ease_in / 2.0).max(0.0)];
            let p2 = [1.0 - (ease_out / 2.0).max(0.0), 1.0 - (-ease_out / 2.0).max(0.0)];
            v = Easing::CubicBezier { p1, p2 }.interpolate(v);
        }
        if p.on("invert") {
            v = 1.0 - v;
        }
        each(i, frac, v.clamp(0.0, 1.0));
    }
}

/// Kotlin `(0 until n).shuffled(java.util.Random(seed))`, which is `Collections.shuffle`.
fn shuffled(n: i32, seed: i64) -> Vec<i32> {
    const MUL: i64 = 0x5DEECE66D;
    const MASK: i64 = (1 << 48) - 1;
    let mut s = (seed ^ MUL) & MASK;
    let mut next = |bits: u32| -> i32 {
        s = (s.wrapping_mul(MUL).wrapping_add(0xB)) & MASK;
        (s >> (48 - bits)) as i32
    };
    let mut next_int = |bound: i32| -> i32 {
        if bound & -bound == bound {
            return ((bound as i64 * next(31) as i64) >> 31) as i32;
        }
        loop {
            let bits = next(31);
            let v = bits % bound;
            if bits.wrapping_sub(v).wrapping_add(bound - 1) >= 0 {
                return v;
            }
        }
    };
    let mut list: Vec<i32> = (0..n).collect();
    for i in (2..=n as usize).rev() {
        let j = next_int(i as i32) as usize;
        list.swap(i - 1, j);
    }
    list
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shuffles_as_java() {
        // From `Collections.shuffle(list, new Random(seed))` on OpenJDK 21.
        assert_eq!(shuffled(10, 42), [4, 6, 2, 1, 7, 9, 8, 5, 3, 0]);
        assert_eq!(shuffled(7, 42), [2, 6, 4, 0, 5, 3, 1]);
        // AM's seed for `seed` 1.37, which Java computes in float.
        let seed = (15_234_322.0f32 + 35_432_882_176.0f32 * 1.37) as i64;
        assert_eq!(seed, 48_558_280_704);
        assert_eq!(shuffled(10, seed), [9, 2, 6, 1, 5, 3, 8, 7, 0, 4]);
    }

    #[test]
    fn ramp_spreads_copies_over_the_range() {
        let p = Params(Vec::new());
        let mut got = Vec::new();
        with_easing(3, &p, |i, frac, v| got.push((i, frac, v)));
        // overlap 1: span 4, so the copies' middles sit at 3/8, 5/8 and 7/8.
        assert_eq!(got, [(0, 0.0, 0.375), (1, 0.5, 0.625), (2, 1.0, 0.875)]);
    }
}
