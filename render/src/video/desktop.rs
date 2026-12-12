//! Desktop decoding with the `ffmpeg` and `ffprobe` command-line tools.
// shortcut: needs ffmpeg and ffprobe on PATH; swap in a decoder library to drop them.

use super::{Planes, Yuv};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;

/// The presentation time of every video packet in `file`, in µs, sorted.
pub fn frame_times(file: &Path) -> Option<Vec<i64>> {
    let out = Command::new(crate::ff_tool("ffprobe"))
        .args(["-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts_time", "-of", "csv=p=0"])
        .arg(file)
        .output()
        .ok()?;
    let mut times: Vec<i64> = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|l| l.trim().trim_end_matches(',').parse::<f64>().ok())
        .map(|s| (s * 1e6).round() as i64)
        .collect();
    times.sort_unstable();
    (!times.is_empty()).then_some(times)
}

#[derive(Clone, Copy)]
struct Info {
    width: usize,
    height: usize,
    bt709: bool,
    full_range: bool,
    /// Clockwise degrees to turn the picture for display.
    rotation: i32,
}

fn info(file: &Path) -> Option<Info> {
    static CACHE: Mutex<Option<HashMap<PathBuf, Info>>> = Mutex::new(None);
    let mut cache = CACHE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(i) = cache.get_or_insert_default().get(file) {
        return Some(*i);
    }
    let out = Command::new(crate::ff_tool("ffprobe"))
        .args(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,color_space,color_range:stream_side_data=rotation"])
        .args(["-of", "default=nw=1"])
        .arg(file)
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let get = |k: &str| text.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('='));
    let i = Info {
        width: get("width")?.parse().ok()?,
        height: get("height")?.parse().ok()?,
        // shortcut: untagged video is taken as BT.601; Android may guess BT.709 for HD.
        bt709: get("color_space") == Some("bt709"),
        full_range: get("color_range") == Some("pc"),
        // The display matrix's rotation is counter-clockwise.
        rotation: get("rotation").and_then(|r| r.parse::<i32>().ok()).map_or(0, |r| -r),
    };
    cache.get_or_insert_default().insert(file.to_owned(), i);
    Some(i)
}

/// Runs ffmpeg for each frame: the desktop only renders tests and exports.
pub struct Decoder(PathBuf);

impl Decoder {
    pub fn open(file: &Path) -> Option<Decoder> {
        Some(Decoder(file.to_owned()))
    }

    pub fn frame(&mut self, pts: i64) -> Option<Planes> {
        frame(&self.0, pts)
    }

    /// `pts` itself: ffmpeg is not asked for sync frames.
    pub fn key_at(&self, pts: i64) -> i64 {
        pts
    }
}

/// The frame presented at `pts` µs, turned as the file says.
fn frame(file: &Path, pts: i64) -> Option<Planes> {
    let i = info(file)?;
    // Half a millisecond early: ffmpeg drops frames before the seek point, and `pts_time` is rounded.
    let seek = format!("{:.6}", (pts - 500).max(0) as f64 / 1e6);
    let out = Command::new(crate::ff_tool("ffmpeg"))
        .args(["-v", "error", "-noautorotate", "-ss", &seek, "-i"])
        .arg(file)
        .args(["-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"])
        .output()
        .ok()?;
    let (w, h) = (i.width, i.height);
    let (cw, ch) = (w.div_ceil(2), h.div_ceil(2));
    let raw = out.stdout;
    if raw.len() < w * h + 2 * cw * ch {
        return None;
    }
    let (y, rest) = raw.split_at(w * h);
    let (u, v) = rest.split_at(cw * ch);
    let p = Yuv { width: w, height: h, y, y_stride: w, u, v, chroma_stride: cw, chroma_step: 1, bt709: i.bt709, full_range: i.full_range };
    Some(p.planes(i.rotation))
}
