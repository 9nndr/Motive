//! Text layers as AM lays them out (`TextElementKt`): Android's `StaticLayout` over Minikin, which
//! shapes with HarfBuzz, at `size * 3` px. Glyphs come out as outlines in the layer's units.

use crate::shapes::{Knot, Outline};
use am_core::model::Align;
use rustybuzz::ttf_parser::{GlyphId, OutlineBuilder, Tag};
use rustybuzz::{Face, Feature, UnicodeBuffer};

/// `fonts.cv.Hf9`: the file in the assets' `fonts` folder for AM's font spec. An empty spec is
/// AM's default, Google Fonts' Roboto at weight 400.
pub fn font_file(spec: &str) -> String {
    let Some((kind, query)) = spec.split_once('?') else { return "Roboto-400.ttf".into() };
    let get = |k: &str| query.split('&').find_map(|kv| kv.strip_prefix(k)?.strip_prefix('='));
    let name = get("name").unwrap_or("Roboto");
    match kind {
        "imported" => name.to_owned(),
        _ => format!("{name}-{}{}.ttf", get("weight").unwrap_or("400"), if get("italic") == Some("1") { "-italic" } else { "" }),
    }
}

/// One line of a `StaticLayout`: its text, trailing spaces and the paragraph's newline included,
/// and its baseline from the layout's top.
struct Line {
    text: String,
    baseline: i32,
}

pub struct TextLayout<'a> {
    face: Face<'a>,
    size: f32,
    /// Letter spacing in px, half before and half after each cluster.
    spacing: f32,
    /// `StaticLayout`'s width: the layer's wrap width.
    pub width: i32,
    /// `StaticLayout.getHeight`.
    pub height: i32,
    lines: Vec<Line>,
}

/// Java's `Math.round`.
fn round(x: f32) -> i32 {
    (x + 0.5).floor() as i32
}

impl<'a> TextLayout<'a> {
    /// `new StaticLayout(text, paint, wrap, align, lineSpacing, 0, true)` with the paint's text size
    /// `size` px and letter spacing `letter` em (`StyleParams.applyTo`).
    pub fn new(font: &'a [u8], text: &str, size: f32, letter: f32, wrap: i32, line_spacing: f32) -> Option<Self> {
        let face = Face::from_slice(font, 0)?;
        let mut layout = TextLayout { face, size, spacing: letter * size, width: wrap, height: 0, lines: Vec::new() };
        let paragraphs: Vec<&str> = text.split('\n').collect();
        let mut texts = Vec::new();
        for (i, p) in paragraphs.iter().enumerate() {
            let newline = if i + 1 < paragraphs.len() { "\n" } else { "" };
            let mut lines = layout.break_paragraph(p);
            if let Some(last) = lines.last_mut() {
                last.push_str(newline);
            }
            texts.extend(lines);
        }
        // `StaticLayout.out` with `includepad`: the first line reaches up to the font's top and the
        // last down to its bottom; spacing goes between lines only.
        let (top, ascent, descent, bottom) = layout.metrics();
        let n = texts.len();
        let mut v = 0;
        for (i, text) in texts.into_iter().enumerate() {
            let above = if i == 0 { top } else { ascent };
            let below = if i + 1 == n { bottom } else { descent };
            let extra = match line_spacing != 1.0 && i + 1 < n {
                true => {
                    let ex = (below - above) as f32 * (line_spacing - 1.0);
                    if ex >= 0.0 { (ex + 0.5) as i32 } else { -((-ex + 0.5) as i32) }
                }
                false => 0,
            };
            layout.lines.push(Line { text, baseline: v - above });
            v += below - above + extra;
        }
        layout.height = v;
        Some(layout)
    }

    /// `Paint.getFontMetricsInt` as Skia gives it from FreeType: top, ascent, descent, bottom.
    fn metrics(&self) -> (i32, i32, i32, i32) {
        let s = self.size / self.face.units_per_em() as f32;
        let hhea = self.face.tables().hhea;
        let bbox = self.face.global_bounding_box();
        let top = (-(bbox.y_max as f32) * s).floor() as i32;
        let bottom = (-(bbox.y_min as f32) * s).ceil() as i32;
        (top, round(-(hhea.ascender as f32) * s), round(-(hhea.descender as f32) * s), bottom)
    }

    /// Glyphs of `s` on one line: id, pen x and y offset in px, and the advance. As AM's frames show
    /// (exp-018), each glyph advance is rounded to whole pixels, the letter spacing is not, and the
    /// advance leaves out the half spacing after the last letter. Minikin leaves ligatures out when
    /// letters are spaced.
    // shortcut: rounds the outline advance; Android takes Skia's hinted advance, which is 1 px off
    // for a few glyphs. Needs a TrueType hinting interpreter to match.
    fn run(&self, s: &str) -> (Vec<(GlyphId, f32, f32)>, f32) {
        let mut buf = UnicodeBuffer::new();
        buf.push_str(s);
        let off = |tag: &[u8; 4]| Feature::new(Tag::from_bytes(tag), 0, ..);
        let features = if self.spacing != 0.0 { vec![off(b"liga"), off(b"clig")] } else { Vec::new() };
        let out = rustybuzz::shape(&self.face, &features, buf);
        let scale = self.size / self.face.units_per_em() as f32;
        let half = self.spacing * 0.5;
        let mut pen = 0.0;
        let mut glyphs = Vec::new();
        let mut cluster = None;
        for (info, pos) in out.glyph_infos().iter().zip(out.glyph_positions()) {
            if cluster != Some(info.cluster) {
                pen += if cluster.is_some() { 2.0 * half } else { half };
                cluster = Some(info.cluster);
            }
            glyphs.push((GlyphId(info.glyph_id as u16), pen + pos.x_offset as f32 * scale, -(pos.y_offset as f32) * scale));
            pen += (pos.x_advance as f32 * scale).round();
        }
        (glyphs, pen)
    }

    fn advance(&self, s: &str) -> f32 {
        self.run(s).1
    }

    /// Greedy breaks after spaces, as `BREAK_STRATEGY_SIMPLE` does: a line takes words while they
    /// fit, trailing spaces not counted.
    // shortcut: a word wider than the line stays whole; Android breaks it between letters. Breaks
    // only after spaces, not at every UAX #14 opportunity (hyphens, CJK).
    fn break_paragraph(&self, p: &str) -> Vec<String> {
        let visible = |s: &str| self.advance(s.trim_end_matches([' ', '\t'])) <= self.width as f32;
        let chars: Vec<(usize, char)> = p.char_indices().collect();
        let mut ends: Vec<usize> = (0..chars.len())
            .filter(|&i| chars[i].1 == ' ' && chars.get(i + 1).is_none_or(|c| c.1 != ' '))
            .map(|i| chars[i].0 + 1)
            .collect();
        ends.push(p.len());
        ends.dedup();
        let mut lines = Vec::new();
        let (mut start, mut fit) = (0, None);
        for &end in &ends {
            if visible(&p[start..end]) {
                fit = Some(end);
                continue;
            }
            if let Some(f) = fit.filter(|&f| f > start) {
                lines.push(p[start..f].to_owned());
                start = f;
            }
            fit = Some(end);
            if !visible(&p[start..end]) {
                lines.push(p[start..end].to_owned());
                start = end;
            }
        }
        if start < p.len() || lines.is_empty() {
            lines.push(p[start..].to_owned());
        }
        lines
    }

    /// `StaticLayout.draw` into a `width` x `height` bitmap (`getTextBitmap`): each line placed as
    /// `Layout.drawText` does, with whole-pixel offsets.
    pub fn bitmap_outlines(&self, align: Align) -> Vec<Outline> {
        let mut out = Vec::new();
        for line in &self.lines {
            let visible = line.text.trim_end_matches([' ', '\t', '\n']);
            let (glyphs, extent) = self.run(visible);
            let max = extent as i32;
            let x = match align {
                Align::Center => (self.width - (max & !1)) >> 1,
                Align::Right => self.width - max,
                _ => 0,
            };
            self.outlines(&glyphs, [x as f32, line.baseline as f32], &mut out);
        }
        out
    }

    /// `getTextPath`: each line as `Paint.getTextPath` places it, anchored at the layout's left
    /// edge, middle or right edge per `align`, centered on the layer's origin.
    pub fn path_outlines(&self, align: Align) -> Vec<Outline> {
        let mut out = Vec::new();
        let w = self.width as f32;
        for line in &self.lines {
            // AM drops one trailing whitespace character, not all of them.
            let mut text = line.text.as_str();
            if let Some(c) = text.chars().last().filter(|c| c.is_whitespace()) {
                text = &text[..text.len() - c.len_utf8()];
            }
            let (glyphs, advance) = self.run(text);
            let x = match align {
                Align::Center => -advance / 2.0,
                Align::Right => w / 2.0 - advance,
                _ => -w / 2.0,
            };
            self.outlines(&glyphs, [x, line.baseline as f32 - self.height as f32 / 2.0], &mut out);
        }
        out
    }

    fn outlines(&self, glyphs: &[(GlyphId, f32, f32)], origin: [f32; 2], out: &mut Vec<Outline>) {
        let s = self.size / self.face.units_per_em() as f32;
        for &(id, x, dy) in glyphs {
            let mut b = Glyph { at: [origin[0] + x, origin[1] + dy], s, out: Vec::new() };
            self.face.outline_glyph(id, &mut b);
            out.extend(b.out);
        }
    }
}

/// Collects one glyph's contours in px, y down, quadratic curves raised to cubic.
struct Glyph {
    at: [f32; 2],
    s: f32,
    out: Vec<Outline>,
}

impl Glyph {
    fn p(&self, x: f32, y: f32) -> [f32; 2] {
        [self.at[0] + x * self.s, self.at[1] - y * self.s]
    }
    fn knots(&mut self) -> &mut Vec<Knot> {
        &mut self.out.last_mut().expect("move_to first").knots
    }
}

impl OutlineBuilder for Glyph {
    fn move_to(&mut self, x: f32, y: f32) {
        let p = self.p(x, y);
        self.out.push(Outline { knots: vec![Knot { p, handle_in: None, handle_out: None }], closed: false, exclude: false });
    }
    fn line_to(&mut self, x: f32, y: f32) {
        let p = self.p(x, y);
        self.knots().push(Knot { p, handle_in: None, handle_out: None });
    }
    fn quad_to(&mut self, x1: f32, y1: f32, x: f32, y: f32) {
        let (c, p) = (self.p(x1, y1), self.p(x, y));
        let k = self.knots();
        let a = k.last().expect("a start point").p;
        let third = |from: [f32; 2]| [from[0] + (c[0] - from[0]) * 2.0 / 3.0, from[1] + (c[1] - from[1]) * 2.0 / 3.0];
        k.last_mut().expect("a start point").handle_out = Some(third(a));
        k.push(Knot { p, handle_in: Some(third(p)), handle_out: None });
    }
    fn curve_to(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) {
        let (c1, c2, p) = (self.p(x1, y1), self.p(x2, y2), self.p(x, y));
        let k = self.knots();
        k.last_mut().expect("a start point").handle_out = Some(c1);
        k.push(Knot { p, handle_in: Some(c2), handle_out: None });
    }
    fn close(&mut self) {
        let k = self.knots();
        // A contour that ends on its start point closes there.
        if k.len() > 1 && k[0].p == k[k.len() - 1].p {
            let last = k.pop().expect("two knots");
            k[0].handle_in = last.handle_in;
        }
        self.out.last_mut().expect("move_to first").closed = true;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn font_specs_name_files() {
        assert_eq!(font_file(""), "Roboto-400.ttf");
        assert_eq!(font_file("googlefonts?name=Fira Sans&weight=700&italic=1"), "Fira Sans-700-italic.ttf");
        assert_eq!(font_file("imported?name=mine.otf"), "mine.otf");
    }
}
